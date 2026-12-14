#!/usr/bin/env python3
"""Decide whether a still wallpaper is safe for the liquid backdrop to decode.

Usage: wallpaper_probe.py PATH

Resolves PATH (following the Omarchy background symlink), then reads only the
image header. Prints one line with the resolved path when the file is a
regular file within MAX_BYTES whose dimensions fit MAX_PIXELS and MAX_SIDE.
Prints nothing and exits 1 otherwise, so the card keeps the flat liquid
material. Unknown or malformed headers are rejected rather than guessed.
"""

import os
import stat
import struct
import sys


MAX_BYTES = 32 * 1024 * 1024
MAX_PIXELS = 48_000_000
MAX_SIDE = 16384
HEADER_BYTES = 64
# JPEG metadata (EXIF, ICC) may sit before the frame header; stop looking
# after this many bytes or markers instead of walking an arbitrary file.
JPEG_SCAN_BYTES = 1024 * 1024
JPEG_MAX_MARKERS = 256
JPEG_SOF = {0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7,
            0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF}


class Rejected(Exception):
    pass


def png_size(head):
    if not head.startswith(b"\x89PNG\r\n\x1a\n") or head[12:16] != b"IHDR":
        raise Rejected("png header")
    return struct.unpack(">II", head[16:24])


def gif_size(head):
    if head[:6] not in (b"GIF87a", b"GIF89a"):
        raise Rejected("gif header")
    return struct.unpack("<HH", head[6:10])


def bmp_size(head):
    if head[:2] != b"BM" or len(head) < 26:
        raise Rejected("bmp header")
    info = struct.unpack("<I", head[14:18])[0]
    if info == 12:
        return struct.unpack("<HH", head[18:22])
    if info < 40:
        raise Rejected("bmp info header")
    width, height = struct.unpack("<ii", head[18:26])
    return width, abs(height)


def webp_size(head):
    if head[:4] != b"RIFF" or head[8:12] != b"WEBP" or len(head) < 30:
        raise Rejected("webp header")
    kind = head[12:16]
    if kind == b"VP8 ":
        if head[23:26] != b"\x9d\x01\x2a":
            raise Rejected("vp8 frame")
        width, height = struct.unpack("<HH", head[26:30])
        return width & 0x3FFF, height & 0x3FFF
    if kind == b"VP8L":
        if head[20] != 0x2F:
            raise Rejected("vp8l signature")
        bits = struct.unpack("<I", head[21:25])[0]
        return (bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1
    if kind == b"VP8X":
        width = int.from_bytes(head[24:27], "little") + 1
        height = int.from_bytes(head[27:30], "little") + 1
        return width, height
    raise Rejected("webp chunk")


def jpeg_size(handle):
    handle.seek(2)
    for _ in range(JPEG_MAX_MARKERS):
        if handle.tell() > JPEG_SCAN_BYTES:
            break
        byte = handle.read(1)
        if byte != b"\xff":
            raise Rejected("jpeg marker")
        marker = handle.read(1)
        while marker == b"\xff":
            marker = handle.read(1)
        if not marker:
            break
        code = marker[0]
        if code == 0x01 or 0xD0 <= code <= 0xD7:
            continue
        if code in (0xD9, 0xDA):
            break
        raw = handle.read(2)
        if len(raw) != 2:
            break
        length = struct.unpack(">H", raw)[0]
        if length < 2:
            raise Rejected("jpeg segment")
        if code in JPEG_SOF:
            frame = handle.read(5)
            if len(frame) != 5:
                break
            height, width = struct.unpack(">HH", frame[1:5])
            return width, height
        handle.seek(length - 2, os.SEEK_CUR)
    raise Rejected("jpeg frame header")


def image_size(handle):
    head = handle.read(HEADER_BYTES)
    if head.startswith(b"\xff\xd8\xff"):
        return jpeg_size(handle)
    if head.startswith(b"\x89PNG"):
        return png_size(head)
    if head.startswith(b"GIF8"):
        return gif_size(head)
    if head.startswith(b"BM"):
        return bmp_size(head)
    if head.startswith(b"RIFF"):
        return webp_size(head)
    raise Rejected("unknown format")


def probe(path):
    """Return (resolved path, width, height) or raise Rejected."""
    if not path:
        raise Rejected("empty path")
    resolved = os.path.realpath(path)
    # O_NONBLOCK so a FIFO or device cannot hang the probe before fstat.
    try:
        fd = os.open(resolved, os.O_RDONLY | os.O_NONBLOCK | os.O_CLOEXEC)
    except OSError:
        raise Rejected("unreadable")
    info = os.fstat(fd)
    if not stat.S_ISREG(info.st_mode):
        os.close(fd)
        raise Rejected("not a regular file")
    with os.fdopen(fd, "rb") as handle:
        if not 0 < info.st_size <= MAX_BYTES:
            raise Rejected("file size")
        try:
            width, height = image_size(handle)
        except (struct.error, IndexError):
            raise Rejected("truncated header")
    if not (0 < width <= MAX_SIDE and 0 < height <= MAX_SIDE):
        raise Rejected("dimensions")
    if width * height > MAX_PIXELS:
        raise Rejected("pixel count")
    return resolved, width, height


def main(argv):
    if len(argv) != 2:
        return 2
    try:
        resolved, _width, _height = probe(argv[1].strip())
    except Rejected:
        return 1
    # One line only; a newline in the path would make it ambiguous.
    if "\n" in resolved:
        return 1
    sys.stdout.write(resolved + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
