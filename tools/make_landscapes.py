#!/usr/bin/env python3
"""Draws assets/landscapes/atlas.png, the ground under the clouds (#64).

One atlas, ten cells of 360x720 side by side: a strip for each of the five levels
that repeats without a seam from top to bottom, then the landmark of each level
with a clear background. The colours stay dim and close together, so ships, shots
and the Sniper's lane stand out, also without colour. No downloaded art: every
pixel comes from this file.

Run `python tools/make_landscapes.py`; `--check` fails when the file differs.
"""

import math
import pathlib
import random
import struct
import sys
import zlib

W, H = 360, 720
CELLS = 10
TAU = math.tau
FLOOR, KEEP = 168, 208
OUT = pathlib.Path(__file__).resolve().parent.parent / "assets" / "landscapes" / "atlas.png"


def noise(seed, cell):
    """Value noise that repeats every H pixels down the strip."""
    rng = random.Random(seed)
    nx, ny = W // cell + 2, H // cell
    grid = [[rng.random() for _ in range(nx)] for _ in range(ny)]

    def at(x, y):
        gx, gy = max(x, 0) / cell, (y % H) / cell
        ix, iy = int(gx), int(gy)
        fx, fy = gx - ix, gy - iy
        fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
        top, low = grid[iy % ny], grid[(iy + 1) % ny]
        ix = min(ix, nx - 2)
        a = top[ix] + (top[ix + 1] - top[ix]) * fx
        b = low[ix] + (low[ix + 1] - low[ix]) * fx
        return a + (b - a) * fy

    return at


class Picture:
    def __init__(self):
        self.pixels = [[(0, 0, 0, 0)] * W for _ in range(H)]

    def fill(self, colour_at):
        for y in range(H):
            self.pixels[y] = [colour_at(x, y) + (255,) for x in range(W)]

    def dot(self, x, y, colour, alpha=255):
        x, y = int(x), int(y) % H
        if 0 <= x < W:
            self.pixels[y][x] = colour + (alpha,)

    def disc(self, cx, cy, r, colour, alpha=255):
        for y in range(int(cy - r), int(cy + r) + 1):
            for x in range(int(cx - r), int(cx + r) + 1):
                if (x - cx) ** 2 + (y - cy) ** 2 <= r * r:
                    self.dot(x, y, colour, alpha)

    def rect(self, x, y, w, h, colour):
        for j in range(int(y), int(y + h)):
            for i in range(int(x), int(x + w)):
                self.dot(i, j, colour)

    def line(self, x0, y0, x1, y1, width, colour):
        steps = int(max(abs(x1 - x0), abs(y1 - y0))) + 1
        for i in range(steps + 1):
            t = i / steps
            self.disc(x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, width / 2, colour)


def shade(colour, amount):
    return tuple(max(0, min(255, int(c + amount))) for c in colour)


def turbine(p, x, y, size, turn):
    p.line(x, y, x + size * 0.5, y + size * 0.9, 3, (60, 80, 56))  # shadow
    for i in range(3):
        a = turn + i * TAU / 3
        p.line(x, y, x + math.cos(a) * size, y + math.sin(a) * size, max(3, size // 10), (176, 182, 188))
    p.disc(x, y, max(3, size // 8), (200, 204, 210))


def dawn_coast():
    p = Picture()
    big, small = noise(1, 60), noise(2, 12)

    def colour(x, y):
        shore = 170 + 45 * math.sin(TAU * y / H) + 22 * math.sin(TAU * 3 * y / H + 1.3) + 14 * small(x // 3, y)
        d = x - shore
        if d < 0:
            sea = (92 + int(24 * (x / W)), 106, 128)  # dawn light on the water; never enemy purple
            ripple = 10 if math.sin(TAU * 36 * y / H + 5 * big(x, y)) > 0.9 else 0
            return (176, 160, 166) if d > -5 else shade(sea, ripple + 14 * big(x, y) - 7)
        if d < 26:
            return shade((172, 134, 104), 14 * small(x, y) - 7)
        return shade((92, 98, 76), 34 * big(x, y) - 17 + 8 * small(x, y))

    p.fill(colour)
    return p


def wind_farms():
    p = Picture()
    tone, grain = noise(3, 90), noise(4, 8)
    fields = [(78, 112, 66), (92, 120, 70), (116, 118, 72), (70, 100, 62), (104, 108, 64)]

    def colour(x, y):
        u, v = x + 0.25 * 120 * math.sin(TAU * y / H), y
        col, row = int((u + 40) // 120), int(v // 90)
        if (u + 40) % 120 < 4 or v % 90 < 4:
            return (112, 108, 86)
        return shade(fields[(col * 3 + row * 2) % len(fields)], 12 * tone(x, y) - 6 + 8 * grain(x, y))

    p.fill(colour)
    for row in range(5):
        turbine(p, 70 + (row % 2) * 40, 60 + row * 144, 30, row * 0.7)
        turbine(p, 250 + (row % 2) * 40, 130 + row * 144, 30, row * 1.1 + 0.4)
    return p


def river_delta():
    p = Picture()
    land, grain = noise(5, 45), noise(6, 9)
    channels = [(180, 60, 1, 0.0, 34), (110, 55, 2, 2.0, 15), (255, 50, 2, 4.2, 15),
                (180, 120, 1, 2.6, 11), (180, 140, 1, 5.4, 9)]

    def colour(x, y):
        wobble = 16 * grain(x // 2, y)
        for centre, swing, turns, phase, width in channels:
            d = abs(x - (centre + swing * math.sin(TAU * turns * y / H + phase) + wobble - 8))
            if d < width / 2:
                return (62, 108, 140)
            if d < width / 2 + 6:
                return (150, 134, 100)
        t = land(x, y)
        base = (128, 118, 84) if t > 0.52 else (94, 112, 80)
        return shade(base, 20 * grain(x, y) - 10)

    p.fill(colour)
    return p


def volcanic_ridges():
    p = Picture()
    rough, grain, hot = noise(7, 48), noise(8, 10), noise(9, 72)

    def colour(x, y):
        ridge = abs(math.sin(TAU * 5 * y / H + x / 42 + 4.5 * rough(x, y)))
        if ridge < 0.07 and hot(x, y) > 0.52:
            return (170, 82, 40)  # lava in the crack
        return shade((60, 50, 52), 46 * ridge - 20 + 14 * grain(x, y))

    p.fill(colour)
    rng = random.Random(10)
    for i in range(6):
        x, y, r = rng.randrange(30, 330), i * 120 + rng.randrange(60), rng.randrange(14, 26)
        p.disc(x, y, r + 7, (86, 72, 70))
        p.disc(x, y, r, (44, 34, 38))
        p.disc(x, y, r // 3, (150, 74, 40))
    return p


def night_citadel():
    p = Picture()
    grain = noise(11, 14)
    p.fill(lambda x, y: shade((22, 28, 52), 12 * grain(x, y) - 6))
    rng = random.Random(12)
    for gy in range(0, H, 48):
        for gx in range(0, W, 45):
            p.rect(gx + 5, gy + 5, 34, 36, shade((36, 44, 74), rng.randrange(-6, 9)))
            for _ in range(rng.randrange(1, 5)):
                p.rect(gx + 9 + rng.randrange(24), gy + 9 + rng.randrange(26), 3, 3, (168, 138, 82))
    for y in range(0, H, 240):
        p.rect(0, y + 116, W, 14, (64, 72, 104))  # the walls
        for x in range(0, W, 24):
            p.rect(x, y + 112, 10, 22, (76, 86, 120))
    return p


def lighthouse():
    p = Picture()
    p.disc(180, 380, 74, (108, 96, 88))
    p.disc(180, 380, 58, (92, 100, 76))
    for i in range(4):
        a = 0.5 + i * TAU / 4
        p.line(180, 370, 180 + math.cos(a) * 150, 370 + math.sin(a) * 150, 7, (214, 190, 140))
    p.disc(180, 370, 34, (210, 210, 214))
    p.disc(180, 370, 24, (172, 70, 66))
    p.disc(180, 370, 12, (246, 222, 150))
    return p


def wind_hub():
    p = Picture()
    p.disc(180, 400, 62, (104, 106, 110))
    p.rect(146, 372, 68, 56, (138, 142, 150))
    turbine(p, 180, 330, 140, -math.pi / 2)
    return p


def great_bridge():
    p = Picture()
    p.rect(0, 352, W, 40, (132, 122, 112))
    p.rect(0, 368, W, 8, (176, 164, 140))
    for x in (100, 260):
        for end in (-95, 95):
            p.line(x, 318, x + end, 362, 4, (188, 180, 164))
            p.line(x, 426, x + end, 382, 4, (188, 180, 164))
        p.rect(x - 9, 310, 18, 124, (158, 92, 70))
    return p


def great_crater():
    p = Picture()
    rough = noise(13, 30)
    for y in range(230, 530):
        for x in range(30, 330):
            d = math.hypot(x - 180, y - 380) + 30 * rough(x, y) - 15
            if d < 34:
                p.dot(x, y, (214, 118, 48))
            elif d < 52:
                p.dot(x, y, (132, 56, 36))
            elif d < 130:
                p.dot(x, y, shade((96, 78, 74), (130 - d) * 0.35 + 24 * rough(x * 2, y)))
    for a in (0.7, 2.6, 4.4):
        p.line(180 + math.cos(a) * 50, 380 + math.sin(a) * 50,
               180 + math.cos(a + 0.2) * 150, 380 + math.sin(a + 0.2) * 150, 9, (190, 92, 42))
    return p


def citadel_keep():
    p = Picture()
    points = [(180 + math.cos(i * TAU / 16) * (150 if i % 2 == 0 else 92),
               380 + math.sin(i * TAU / 16) * (150 if i % 2 == 0 else 92)) for i in range(16)]
    p.disc(180, 380, 94, (44, 50, 82))
    for i in range(16):
        p.line(*points[i], *points[(i + 1) % 16], 14, (112, 122, 160))
    p.rect(136, 336, 88, 88, (82, 90, 128))
    p.rect(154, 354, 52, 52, (120, 130, 170))
    for x, y in points[::2]:
        p.disc(x, y, 7, (228, 190, 100))
    p.disc(180, 380, 13, (240, 206, 116))
    return p


def lift(pixel):
    """The game shows the atlas at 0.8 of these colours. The sky it replaces was light, which is
    what makes the dark jet easy to see (and what the browser checks find it by), so every spot
    is lightened to at least FLOOR, keeping its hue and its order of light and shade."""
    r, g, b, a = pixel
    top = max(r, g, b)
    if a == 0 or top >= KEEP:
        return pixel
    lifted = FLOOR + top * (KEEP - FLOOR) // KEEP
    if top < 24:
        return (*(c + lifted - top for c in (r, g, b)), a)
    return (*(c * lifted // top for c in (r, g, b)), a)


def png():
    cells = [make() for make in (dawn_coast, wind_farms, river_delta, volcanic_ridges, night_citadel,
                                 lighthouse, wind_hub, great_bridge, great_crater, citadel_keep)]
    raw = bytearray()
    for y in range(H):
        raw.append(0)
        for cell in cells:
            for pixel in cell.pixels[y]:
                raw.extend(lift(pixel))

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    header = struct.pack(">IIBBBBB", W * CELLS, H, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) \
        + chunk(b"IEND", b""), bytes(raw)


def check_seams(raw):
    """A strip's last row runs on into its first as smoothly as its rows do."""
    line = W * CELLS * 4 + 1

    def step(cell, a, b):
        start = cell * W * 4 + 1
        one, two = raw[a * line + start:a * line + start + W * 4], raw[b * line + start:b * line + start + W * 4]
        return sum(abs(x - y) for x, y in zip(one, two)) / (W * 4)

    for cell in range(CELLS // 2):
        inside = sorted(step(cell, y, y + 1) for y in range(H - 1))
        if step(cell, H - 1, 0) > inside[int(len(inside) * 0.99)] + 1:
            sys.exit("landscape strip %d has a seam" % (cell + 1))


def check_colours(raw):
    """No ground pixel is as dark as the jet or as purple as the enemies, as shown at 0.8."""
    line = W * CELLS * 4 + 1
    for y in range(H):
        row = raw[y * line + 1:(y + 1) * line]
        for r, g, b, a in zip(row[0::4], row[1::4], row[2::4], row[3::4]):
            if a and (max(r, g, b) * 0.8 < 130 or (r * 0.8 > g * 0.8 + 25 and b * 0.8 > r * 0.8 + 10 and b * 0.8 < 170)):
                sys.exit("landscape colour %s hides the jet or looks like an enemy" % ((r, g, b),))


def main():
    data, raw = png()
    check_colours(raw)
    check_seams(raw)
    if "--check" in sys.argv:
        # Compare the pixels, not the bytes: zlib versions compress differently.
        old = OUT.read_bytes()
        start = old.index(b"IDAT")
        size = struct.unpack(">I", old[start - 4:start])[0]
        if zlib.decompress(old[start + 4:start + 4 + size]) != raw:
            sys.exit("landscape atlas differs from tools/make_landscapes.py")
        print("landscape atlas matches")
        return
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_bytes(data)
    print("wrote %s (%d KB)" % (OUT.name, len(data) // 1024))


if __name__ == "__main__":
    main()
