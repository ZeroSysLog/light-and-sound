"""Draw FLYBACK's dart and three bridge lights in a compact indexed macOS icon."""

from math import ceil
import struct
import zlib


# The first index is transparent. Use the tile's RGB even outside it to avoid
# a dark fringe when the 256 px representation is resampled in Finder.
COLORS = [(13, 32, 82), (13, 32, 82), (255, 146, 51), (245, 252, 255), (61, 203, 255)]
SHAPES = (
    (2, [(81, 121), (91, 131), (47, 156), (47, 143)]),
    (2, [(95, 137), (105, 147), (55, 182), (50, 170)]),
    (2, [(111, 153), (121, 163), (79, 205), (68, 196)]),
    (3, [(46, 96), (206, 49), (103, 123)]),
    (4, [(115, 137), (206, 49), (152, 202)]),
)


def scan(width, row):
    """Intersect one supersampled row with the rounded tile and five polygons."""
    scale = width / 256
    y = (row + .5) / scale
    result = bytearray(width)

    def span(x):
        return ceil(scale*x - .5)

    if 20 <= y < 236:
        d = max(0, abs(y-128)-50)
        r = 50 + (58**2.5 - d**2.5)**.4
        a, b = span(128-r), span(128+r)
        result[a:b] = bytes([1]) * (b-a)
    for ink, points in SHAPES:
        edges = []
        for (x1, y1), (x2, y2) in zip(points, points[1:] + points[:1]):
            if (y1 <= y) != (y2 <= y):
                edges.append(span(x1 + (x2-x1) * (y-y1) / (y2-y1)))
        edges.sort()
        for left, right in zip(edges[::2], edges[1::2]):
            result[left:right] = bytes([ink]) * (right-left)
    return result


def chunk(key, data):
    return struct.pack(">I", len(data)) + key + data + struct.pack(">I", zlib.crc32(key+data))


def png(size, quality=3):
    """Quantize only the colors actually used by the 3x3 sample grid."""
    samples = quality**2
    colors = {}
    cache = {}
    pixels = bytearray()
    for y in range(size):
        rows = [scan(size*quality, y*quality + i) for i in range(quality)]
        pixels.append(0)
        for x in range(0, size*quality, quality):
            ids = b"".join(row[x:x+quality] for row in rows)
            if ids not in cache:
                rgb = tuple(round(sum(c) / samples) for c in zip(*(COLORS[i] for i in ids)))
                rgba = rgb + (round(255 * (1 - ids.count(0)/samples)),)
                cache[ids] = colors.setdefault(rgba, len(colors))
            pixels.append(cache[ids])
    palette = bytes(c for color in colors for c in color[:3])
    alpha = bytes(color[3] for color in colors).rstrip(b"\xff")
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 3, 0, 0, 0))
            + chunk(b"PLTE", palette) + chunk(b"tRNS", alpha)
            + chunk(b"IDAT", zlib.compress(pixels, 9)) + chunk(b"IEND", b""))


def make_icon():
    body = b""
    for key, size in ((b"icp5", 32), (b"ic08", 256)):
        image = png(size)
        body += key + struct.pack(">I", len(image)+8) + image
    return b"icns" + struct.pack(">I", len(body)+8) + body
