#!/usr/bin/env python3
"""Asks a running QEMU (monitor on a unix socket) for a screenshot and saves it as PNG.
Pure Python, no extra packages. usage: python3 qemu-shot.py <monitor-socket> <out.png>"""
import os
import socket
import struct
import sys
import time
import zlib


def read_ppm(path):
    with open(path, "rb") as f:
        data = f.read()
    pos = 0
    tokens = []
    while len(tokens) < 4:
        while data[pos:pos + 1].isspace():
            pos += 1
        if data[pos:pos + 1] == b"#":
            while data[pos:pos + 1] != b"\n":
                pos += 1
            continue
        start = pos
        while not data[pos:pos + 1].isspace():
            pos += 1
        tokens.append(data[start:pos])
    pos += 1
    if tokens[0] != b"P6":
        raise ValueError("not a P6 ppm")
    w, h = int(tokens[1]), int(tokens[2])
    return w, h, data[pos:pos + w * h * 3]


def write_png(path, w, h, rgb):
    def chunk(tag, payload):
        body = tag + payload
        return struct.pack(">I", len(payload)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    rows = b"".join(b"\x00" + rgb[y * w * 3:(y + 1) * w * 3] for y in range(h))
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(rows, 6))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


def main():
    sock_path, out = sys.argv[1], sys.argv[2]
    tmp = out + ".ppm"
    if os.path.exists(tmp):
        os.remove(tmp)
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(10)
    s.connect(sock_path)
    time.sleep(0.5)
    try:
        s.recv(65536)
    except socket.timeout:
        pass
    s.sendall(("screendump %s\n" % tmp).encode())
    deadline = time.time() + 30
    last = -1
    while time.time() < deadline:
        if os.path.exists(tmp):
            size = os.path.getsize(tmp)
            if size > 0 and size == last:
                break
            last = size
        time.sleep(0.5)
    s.close()
    if not os.path.exists(tmp):
        sys.exit("QEMU did not write a screenshot")
    w, h, rgb = read_ppm(tmp)
    write_png(out, w, h, rgb)
    os.remove(tmp)
    print("saved %s (%dx%d)" % (out, w, h))


if __name__ == "__main__":
    main()
