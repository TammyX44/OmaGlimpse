"""The liquid backdrop only decodes wallpapers the probe accepts.

Builds headers for each still format the plate accepts and checks the byte,
side and pixel caps, plus the rejects for unknown, truncated and special files.
"""

import importlib.util
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest
import zlib


HELPER = Path(__file__).resolve().parents[1] / "scripts" / "wallpaper_probe.py"
SPEC = importlib.util.spec_from_file_location("wallpaper_probe", HELPER)
probe = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(probe)


def png(width, height):
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    chunk = struct.pack(">I", len(ihdr)) + b"IHDR" + ihdr
    return (b"\x89PNG\r\n\x1a\n" + chunk
            + struct.pack(">I", zlib.crc32(b"IHDR" + ihdr)) + b"\0" * 32)


def jpeg(width, height, exif=0):
    app1 = b"\xff\xe1" + struct.pack(">H", exif + 2) + b"\0" * exif if exif else b""
    sof = b"\xff\xc0" + struct.pack(">HBHHB", 11, 8, height, width, 1) + b"\x01\x11\x00"
    return b"\xff\xd8" + b"\xff\xe0" + struct.pack(">H", 16) + b"JFIF\0" + b"\0" * 9 + app1 + sof + b"\xff\xd9"


def gif(width, height):
    return b"GIF89a" + struct.pack("<HH", width, height) + b"\0" * 40


def bmp(width, height):
    return (b"BM" + b"\0" * 12 + struct.pack("<I", 40)
            + struct.pack("<ii", width, height) + b"\0" * 40)


def webp_vp8x(width, height):
    payload = b"\0" * 4 + (width - 1).to_bytes(3, "little") + (height - 1).to_bytes(3, "little")
    return b"RIFF" + struct.pack("<I", 30) + b"WEBP" + b"VP8X" + struct.pack("<I", 10) + payload + b"\0" * 20


def webp_vp8l(width, height):
    bits = (width - 1) | ((height - 1) << 14)
    return (b"RIFF" + struct.pack("<I", 30) + b"WEBP" + b"VP8L" + struct.pack("<I", 5)
            + b"\x2f" + struct.pack("<I", bits) + b"\0" * 20)


def webp_vp8(width, height):
    frame = b"\0\0\0" + b"\x9d\x01\x2a" + struct.pack("<HH", width, height)
    return b"RIFF" + struct.pack("<I", 30) + b"WEBP" + b"VP8 " + struct.pack("<I", 10) + frame + b"\0" * 20


class WallpaperProbeTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)

    def write(self, name, data):
        path = os.path.join(self.dir.name, name)
        with open(path, "wb") as handle:
            handle.write(data)
        return path

    def run_probe(self, path):
        return subprocess.run([sys.executable, "-I", str(HELPER), path],
                              capture_output=True, text=True, timeout=10)

    def test_reads_dimensions_of_every_still_format(self):
        cases = {
            "a.png": (png, 3840, 2160),
            "b.jpg": (jpeg, 5120, 2880),
            "c.gif": (gif, 640, 480),
            "d.bmp": (bmp, 1920, 1080),
            "e.webp": (webp_vp8x, 10456, 3455),
            "f.webp": (webp_vp8l, 2560, 1440),
            "g.webp": (webp_vp8, 1366, 768),
        }
        for name, (build, width, height) in cases.items():
            with self.subTest(name=name):
                path = self.write(name, build(width, height))
                self.assertEqual(probe.probe(path), (path, width, height))

    def test_jpeg_frame_after_large_metadata(self):
        path = self.write("exif.jpg", jpeg(4000, 3000, exif=60000))
        self.assertEqual(probe.probe(path)[1:], (4000, 3000))

    def test_accepts_largest_stock_wallpaper_size(self):
        path = self.write("wide.png", png(10456, 3455))
        self.assertEqual(probe.probe(path)[1:], (10456, 3455))

    def test_rejects_too_many_pixels(self):
        path = self.write("big.png", png(9000, 6000))
        with self.assertRaises(probe.Rejected):
            probe.probe(path)

    def test_rejects_a_side_over_the_cap(self):
        path = self.write("tall.png", png(probe.MAX_SIDE + 1, 100))
        with self.assertRaises(probe.Rejected):
            probe.probe(path)

    def test_rejects_zero_dimensions(self):
        path = self.write("zero.png", png(0, 100))
        with self.assertRaises(probe.Rejected):
            probe.probe(path)

    def test_rejects_files_over_the_byte_cap_without_reading_them(self):
        path = self.write("huge.png", png(1920, 1080))
        os.truncate(path, probe.MAX_BYTES + 1)
        with self.assertRaises(probe.Rejected):
            probe.probe(path)

    def test_rejects_unknown_truncated_and_empty_files(self):
        for name, data in {"x.png": b"not an image", "t.png": b"\x89PNG\r\n\x1a\n",
                           "t.jpg": b"\xff\xd8\xff\xe0\x00", "e.png": b"",
                           "v.webp": b"RIFF\0\0\0\0WEBPVP8 "}.items():
            with self.subTest(name=name):
                with self.assertRaises(probe.Rejected):
                    probe.probe(self.write(name, data))

    def test_rejects_directories_and_fifos_without_blocking(self):
        fifo = os.path.join(self.dir.name, "pipe.png")
        os.mkfifo(fifo)
        for path in (self.dir.name, fifo, os.path.join(self.dir.name, "missing.png")):
            with self.subTest(path=path):
                result = self.run_probe(path)
                self.assertEqual(result.returncode, 1)
                self.assertEqual(result.stdout, "")

    def test_cli_prints_the_resolved_path_through_a_symlink(self):
        target = self.write("real.jpg", jpeg(1920, 1080))
        link = os.path.join(self.dir.name, "background")
        os.symlink(target, link)
        result = self.run_probe(link)
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stdout, os.path.realpath(target) + "\n")

    def test_cli_prints_nothing_for_a_rejected_wallpaper(self):
        result = self.run_probe(self.write("big.png", png(12000, 8000)))
        self.assertEqual(result.returncode, 1)
        self.assertEqual(result.stdout, "")


if __name__ == "__main__":
    unittest.main()
