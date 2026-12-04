#!/usr/bin/env python3
"""Draws the store launcher icon (an amber sun on a dark rounded square) as a PNG.
Pure Python, no extra packages. usage: python3 make-icon.py <out.png> [size]"""
import math
import os
import struct
import sys
import zlib


def seg_dist(px, py, ax, ay, bx, by):
    vx, vy = bx - ax, by - ay
    t = max(0.0, min(1.0, ((px - ax) * vx + (py - ay) * vy) / (vx * vx + vy * vy)))
    return math.hypot(px - (ax + t * vx), py - (ay + t * vy))


def sample(x, y):
    """Colour (r, g, b, a) at a point; x and y run from 0 to 1."""
    # rounded dark square
    r = 0.22
    dx = max(abs(x - 0.5) - (0.5 - r), 0.0)
    dy = max(abs(y - 0.5) - (0.5 - r), 0.0)
    if math.hypot(dx, dy) > r:
        return (0, 0, 0, 0)
    rgb = (31, 42, 54)
    d = math.hypot(x - 0.5, y - 0.5)
    # sun rays
    for k in range(8):
        a = k * math.pi / 4
        ax, ay = 0.5 + 0.33 * math.cos(a), 0.5 + 0.33 * math.sin(a)
        bx, by = 0.5 + 0.42 * math.cos(a), 0.5 + 0.42 * math.sin(a)
        if seg_dist(x, y, ax, ay, bx, by) < 0.03:
            rgb = (255, 190, 80)
    # sun disc with a gradient from light centre to deep amber edge
    if d < 0.26:
        t = d / 0.26
        rgb = (255, int(220 - 80 * t), int(120 - 80 * t))
    return (rgb[0], rgb[1], rgb[2], 255)


def render(size, ss=4):
    rows = []
    for j in range(size):
        row = bytearray([0])
        for i in range(size):
            acc = [0, 0, 0, 0]
            for sj in range(ss):
                for si in range(ss):
                    c = sample((i + (si + 0.5) / ss) / size, (j + (sj + 0.5) / ss) / size)
                    a = c[3]
                    acc[0] += c[0] * a
                    acc[1] += c[1] * a
                    acc[2] += c[2] * a
                    acc[3] += a
            n = ss * ss
            if acc[3] == 0:
                row += bytes([0, 0, 0, 0])
            else:
                row += bytes([acc[0] // acc[3], acc[1] // acc[3], acc[2] // acc[3], acc[3] // n])
        rows.append(bytes(row))
    return b"".join(rows)


def write_png(path, size, raw):
    def chunk(tag, data):
        body = tag + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9))
    png += chunk(b"IEND", b"")
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    with open(path, "wb") as f:
        f.write(png)


if __name__ == "__main__":
    out = sys.argv[1]
    sz = int(sys.argv[2]) if len(sys.argv) > 2 else 64
    write_png(out, sz, render(sz))
    print("wrote", out, sz, "x", sz)
