"""FLYBACK II REAL. Sunlit canal, skyline and the folded wing from FLYBACK II."""

from math import ceil
from pathlib import Path
import struct
import sys
import zlib


def blend(a, b, t):
    return bytes(round(x + (y-x)*t) for x, y in zip(a, b)) + b"\xff"


def scan(width, row):
    scale = width / 256
    y = (row+.5) / scale
    rgba = bytearray(4*width)
    if not 20 <= y < 236:
        return rgba
    d = max(0, abs(y-128)-50)
    radius = 50 + (58**2.5-d**2.5)**.4

    def span(left, right, color):
        i = ceil(scale*max(128-radius, left)-.5)
        j = ceil(scale*min(128+radius, right)-.5)
        if i < j:
            rgba[4*i:4*j] = color * (j-i)

    if y < 161:
        sky = blend((35, 78, 103), (255, 164, 94), min(1, (y-20)/99))
        if y >= 119:
            sky = blend((255, 164, 94), (255, 215, 155), (y-119)/42)
        span(0, 256, sky)
        for k in range(64, 0, -1):
            extent = 28 + k*1.25
            delta = extent**2-(y-123)**2
            if delta > 0:
                span(145-delta**.5, 145+delta**.5, blend(sky, (255, 218, 146), (1-k/64)**2))
        if abs(y-123) < 28:
            dx = (28**2-(y-123)**2)**.5
            span(145-dx, 145+dx, bytes((255, 252, 214, 255)))
        for level, floor, ink in [(0, 151, (200, 116, 84)), (1, 158, (135, 77, 72))]:
            for i in range(23):
                left = 14 + 11*i + level*4
                if y >= floor-(13*i+7*level)%18:
                    span(left, left+10, bytes((*ink, 255)))
    else:
        depth = y-161
        span(0, 256, blend((255, 176, 92), (127, 69, 58), depth/75))
        ripple = int(0.7*depth)
        shine = 5+.19*depth+((ripple*ripple*13+5*ripple)%19)
        span(145-shine+(ripple*29)%9, 145+shine, blend((255, 236, 158), (253, 129, 62), depth/75))
    for x, w, top, bottom in [(30, 39, 100, 209), (67, 15, 130, 185), (81, 18, 112, 177),
                             (84, 11, 108, 177), (99, 18, 146, 171), (113, 11, 136, 167),
                             (167, 18, 131, 168), (182, 22, 106, 174), (190, 5, 98, 174),
                             (197, 24, 124, 185), (215, 23, 83, 207)]:
        if top <= y < bottom:
            color = blend((40, 42, 53), (127, 70, 57), max(0, 1-(bottom-166)/20))
            span(x, x+w, color)
            if x < 145:
                span(x+w-1.5, x+w, bytes((243, 154, 80, 255)))
            else:
                span(x, x+1.5, bytes((243, 154, 80, 255)))
    ink = bytes((13, 31, 43, 255))
    for x, w, top in [(10, 29, 77), (48, 18, 152), (62, 21, 141), (65, 15, 136),
                      (71, 1.5, 122), (211, 40, 113), (188, 25, 147), (204, 14, 141)]:
        if y >= top:
            span(x, x+w, ink)
    if y >= 161:
        t = y-161
        span(0, 141-1.18*t, ink)
        span(149+1.18*t, 256, ink)
    # Two broad folds and one thin folded-back edge keep the dart legible at 32 px.
    for color, points in [
        ((37, 50, 60), [(96, 94), (99, 130), (203, 48)]),
        ((255, 249, 227), [(50, 89), (96, 99), (203, 48)]),
        ((255, 255, 247), [(102, 109), (145, 123), (203, 48)]),
        ((178, 108, 77), [(102, 109), (99, 130), (119, 114)])]:
        edges = [a+(b-a)*(y-u)/(v-u) for (a, u), (b, v) in zip(points, points[1:]+points[:1])
                 if (u <= y) != (v <= y)]
        if edges:
            span(min(edges), max(edges), bytes((*color, 255)))
    return rgba


def chunk(key, data):
    return struct.pack(">I", len(data)) + key + data + struct.pack(">I", zlib.crc32(key+data))


def png(size):
    quality = min(4, 1024//size)
    pixels = bytearray()
    for y in range(size):
        pixels.append(0)
        rows = [scan(size*quality, y*quality+i) for i in range(quality)]
        if quality == 1:
            pixels.extend(rows[0])
            continue
        for x in range(0, 4*size*quality, 4*quality):
            values = b"".join(r[x:x+4*quality] for r in rows)
            count = sum(values[3::4])//255
            if count == 0:
                pixels.extend(b"\x00"*4)
            else:
                pixels.extend((sum(values[k::4])+count//2)//count for k in range(3))
                pixels.append(round(255*count/(quality**2)))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(pixels, 9)) + chunk(b"IEND", b""))


def make_icon():
    body = bytearray()
    for key, size in ((b"icp4", 16), (b"icp5", 32), (b"icp6", 64), (b"ic07", 128),
                      (b"ic08", 256), (b"ic09", 512), (b"ic10", 1024)):
        image = png(size)
        body.extend(key + struct.pack(">I", len(image)+8) + image)
    return b"icns" + struct.pack(">I", len(body)+8) + body


if __name__ == "__main__":
    Path(sys.argv[1]).write_bytes(make_icon())
