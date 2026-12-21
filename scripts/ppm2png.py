#!/usr/bin/env python3
"""Convert a binary PPM (QEMU screendump) to PNG using only the stdlib."""
import struct, sys, zlib

def chunk(tag, data):
    c = struct.pack(">I", len(data)) + tag + data
    return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

src, dst = sys.argv[1], sys.argv[2]
with open(src, "rb") as f:
    assert f.readline().strip() == b"P6"
    line = f.readline()
    while line.startswith(b"#"):
        line = f.readline()
    w, h = map(int, line.split())
    maxval = int(f.readline())
    assert maxval == 255
    raw = f.read()
stride = w * 3
rows = b"".join(b"\x00" + raw[i*stride:(i+1)*stride] for i in range(h))
png = (b"\x89PNG\r\n\x1a\n"
       + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
       + chunk(b"IDAT", zlib.compress(rows, 6))
       + chunk(b"IEND", b""))
with open(dst, "wb") as f:
    f.write(png)
print(f"{dst}: {w}x{h}")
