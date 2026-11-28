"""Draws BB's Tour Guide's own journal textures (BBQuest/Media) as 32-bit TGA: white shapes whose alpha is the ink, so
the addon tints them with SetVertexColor.

  stamp.tga  a passport stamp: a thick outer ring and a thin inner ring, with slightly uneven ink (fixed seed, so the
             file comes out the same every run)
  stamp_disc.tga  a soft filled disc as wide as the stamp's outer ring, laid under it (tinted dark) so the stamp's
             text reads over any ground

Run: python tools/make_journal_media.py
"""
import math
import os
import random
import struct

OUT = os.path.join(os.path.dirname(__file__), "..", "BBQuest", "Media")


def write_tga(path, size, alpha):
    # uncompressed true-colour, 32 bits, origin top-left (descriptor 0x28: 8 alpha bits + top-left)
    head = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 0x28)
    px = bytearray()
    for y in range(size):
        for x in range(size):
            px += bytes((255, 255, 255, alpha[y][x]))
    with open(path, "wb") as f:
        f.write(head + px)


def stamp(size=256):
    rnd = random.Random(7)
    c = (size - 1) / 2
    # ink speckle: a coarse grid of random strengths, smoothly sampled
    g = 16
    grid = [[0.78 + 0.22 * rnd.random() for _ in range(g + 1)] for _ in range(g + 1)]

    def ink(x, y):
        gx, gy = x / size * g, y / size * g
        i, j = int(gx), int(gy)
        fx, fy = gx - i, gy - j
        a = grid[j][i] * (1 - fx) + grid[j][i + 1] * fx
        b = grid[j + 1][i] * (1 - fx) + grid[j + 1][i + 1] * fx
        return a * (1 - fy) + b * fy

    def band(d, r0, r1):  # 1 inside [r0, r1], soft 1 px edges
        return max(0.0, min(1.0, d - r0 + 0.5, r1 - d + 0.5))

    out = []
    for y in range(size):
        row = []
        for x in range(size):
            d = math.hypot(x - c, y - c)
            v = max(band(d, size * 0.425, size * 0.49), band(d, size * 0.385, size * 0.4))
            row.append(int(round(255 * v * ink(x, y))))
        out.append(row)
    return out


def disc(size=256):
    c = (size - 1) / 2
    r = size * 0.47
    out = []
    for y in range(size):
        row = []
        for x in range(size):
            d = math.hypot(x - c, y - c)
            row.append(int(round(255 * max(0.0, min(1.0, (r - d) / 6 + 0.5)))))
        out.append(row)
    return out


if __name__ == "__main__":
    for name, img in (("stamp.tga", stamp()), ("stamp_disc.tga", disc())):
        write_tga(os.path.join(OUT, name), 256, img)
        print("wrote", os.path.join(OUT, name))
