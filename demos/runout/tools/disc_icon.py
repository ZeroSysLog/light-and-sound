"""Draw the record and stylus directly into a small indexed macOS icon."""

import binascii
from functools import lru_cache
from math import atan2, cos, hypot, sin, sqrt
import struct
import zlib


def palette():
    colors = []
    for start, end, count in [
        ((9, 10, 15), (48, 53, 64), 14),
        ((13, 17, 24), (202, 213, 212), 32),
        ((74, 36, 17), (255, 209, 128), 16),
    ]:
        for i in range(count):
            colors.extend(round(a + (b - a) * i / (count - 1)) for a, b in zip(start, end))
    return bytes(colors)


def stylus_distance(x, y):
    # A pivot beyond the upper right edge points the arm at the outer groove.
    ax, ay, bx, by = 1.11, -0.12, 0.52, 0.145
    dx, dy = bx - ax, by - ay
    t = max(0, min(1, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)))
    return hypot(x - ax - dx * t, y - ay - dy * t), t


def ink(x, y, scale):
    # Round the tile and trace a narrow bevel on its lit edge.
    qx, qy = abs(x) - .62, abs(y) - .62
    edge = hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - .26
    if edge >= 0:
        return 0
    idx = 1 + round(9 * (1 - (y + 1) / 2)) + (2 if edge > -1.6 / scale else 0)
    dx, dy = x + .045, y - .01
    r = hypot(dx, dy)
    if r < .694:
        theta = atan2(dy, dx)
        sheen = (.5 + .5 * cos(2 * theta + .94)) ** 6
        groove = .5 + .5 * cos(2 * 3.14159 * r * min(40, scale / 6) + theta)
        value = .035 + sheen * (.25 + .44 * groove) + groove * .12
        if .681 < r:
            value = .4 + .55 * sheen
        if r < .162:
            value = .12 + .18 * (1 - r / .162)
        idx = 14 + round(31 * value)
        if r < .027:
            idx = 44
    d, along = stylus_distance(x, y)
    width = (.026 if along < .66 else .043) * (1 - .78 * max(0, (along - .80) / .20))
    if d < width:
        idx = 46 + round(15 * sqrt(max(0, 1 - d / width)))
    if hypot(x - .52, y - .145) < .014:
        idx = 61
    return idx


def chunk(kind, payload):
    return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", binascii.crc32(kind + payload))


def filtered_idat(rows, size):
    # Pick a whole-image filter or an independently selected filter per row.
    # PNG contains one-byte palette indices, so the predictors act on bytes.
    candidates = [bytearray() for _ in range(6)]
    above = bytes(size)
    for offset in range(0, len(rows), size + 1):
        row = rows[offset+1:offset+1+size]
        proposals = [bytearray([kind]) for kind in range(5)]
        for x, current in enumerate(row):
            left = row[x-1] if x else 0
            up = above[x]
            corner = above[x-1] if x else 0
            p = left + up - corner
            pa, pb, pc = abs(p-left), abs(p-up), abs(p-corner)
            paeth = left if pa <= pb and pa <= pc else up if pb <= pc else corner
            for data, predictor in zip(proposals, (0, left, up, (left+up)//2, paeth)):
                data.append((current - predictor) & 255)
        for variant, row_data in zip(candidates, proposals):
            variant.extend(row_data)
        candidates[-1].extend(min(proposals, key=lambda b: sum(min(v,256-v) for v in b[1:])))
        above = row
    outputs = []
    for raw in candidates:
        for strategy in (zlib.Z_DEFAULT_STRATEGY, zlib.Z_FILTERED):
            encoder = zlib.compressobj(9, zlib.DEFLATED, 15, 8, strategy)
            outputs.append(encoder.compress(raw) + encoder.flush())
    return min(outputs, key=len)


def icon_png(size, filtered=False):
    rows = bytearray()
    for j in range(size):
        rows.append(0)
        for i in range(size):
            rows.append(ink((i + .5) * 2 / size - 1, (j + .5) * 2 / size - 1, size))
    return (b"\x89PNG\r\n\x1a\n" +
            chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 3, 0, 0, 0)) +
            chunk(b"PLTE", palette()) + chunk(b"tRNS", b"\0") +
            chunk(b"IDAT", filtered_idat(rows,size) if filtered else zlib.compress(rows, 9)) +
            chunk(b"IEND", b""))


@lru_cache(maxsize=2)
def make_icon(filtered=False):
    contents = bytearray()
    for kind, size in [(b"icp5", 32), (b"ic08", 256)]:
        png = icon_png(size, filtered)
        contents.extend(kind + struct.pack(">I", len(png) + 8) + png)
    return b"icns" + struct.pack(">I", len(contents) + 8) + contents
