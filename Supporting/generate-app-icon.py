#!/usr/bin/env python3
"""Generate a 1024x1024 RGB PNG app icon without third-party libraries."""
import struct
import zlib
from pathlib import Path

W = H = 1024
BG = (11, 18, 32)
COLORS = [
    (29, 155, 209),
    (45, 212, 191),
    (59, 130, 246),
    (16, 185, 129),
]

rows = []
for y in range(H):
    row = bytearray([0])  # filter type 0
    for x in range(W):
        c = BG
        margin = 120
        gap = 28
        cell = (W - 2 * margin - 3 * gap) // 4
        if margin <= x < W - margin and margin <= y < H - margin:
            gx = (x - margin) // (cell + gap)
            gy = (y - margin) // (cell + gap)
            ox = (x - margin) % (cell + gap)
            oy = (y - margin) % (cell + gap)
            if gx < 4 and gy < 4 and ox < cell and oy < cell:
                base = COLORS[(gx + gy) % len(COLORS)]
                # slight vertical shade per tile
                shade = 1.0 - 0.18 * (oy / cell)
                c = tuple(int(v * shade) for v in base)
        row.extend(c)
    rows.append(bytes(row))

raw = b"".join(rows)


def chunk(tag: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


png = b"\x89PNG\r\n\x1a\n"
png += chunk(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, 2, 0, 0, 0))
png += chunk(b"IDAT", zlib.compress(raw, 9))
png += chunk(b"IEND", b"")

out = Path(__file__).parent / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon-1024.png"
out.parent.mkdir(parents=True, exist_ok=True)
out.write_bytes(png)
print(f"wrote {out} ({len(png)} bytes)")
