"""FLYBACK II DUSK. A folded wing over the switchback street at sunset."""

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

    def solid(r, g, b):
        return bytes((r, g, b, 255))

    def polygon(color, points):
        edges = [a+(b-a)*(y-u)/(v-u) for (a, u), (b, v) in zip(points, points[1:]+points[:1])
                 if (u <= y) != (v <= y)]
        if edges:
            span(min(edges), max(edges), color)

    # Dusk sky. The halo and evening haze share the same light axis.
    horizon = 162
    if y < horizon:
        stops = [(20,(24,25,73)), (60,(75,53,123)), (92,(179,66,116)),
                 (127,(255,107,70)), (horizon,(255,198,108))]
        for (top, a), (bottom, b) in zip(stops, stops[1:]):
            if top <= y < bottom:
                sky = blend(a, b, (y-top)/(bottom-top))
                break
        span(0, 256, sky)
        for k in range(56, 0, -1):
            extent = 25 + k*1.1
            delta = extent**2-(y-145)**2
            if delta > 0:
                span(154-delta**.5, 154+delta**.5, blend(sky, (255, 205, 95), (1-k/56)**2))
        if abs(y-145) < 24:
            dx = (24**2-(y-145)**2)**.5
            span(154-dx, 154+dx, blend((255, 254, 220), (255, 226, 134), (y-120)/50))
        # Edge-on clouds, in two widely separated layers.
        for x, v, w, h in [(12,103,84,2.2),(55,110,65,1.7),(148,139,72,1.2),(184,88,72,1.8)]:
            polygon(blend(sky, (255, 164, 119), .61), [(x,v),(x+.35*w,v-h),(x+w,v)])
        for layer, base, ink in [(0,158,(234,122,76)), (1,162,(182,80,78))]:
            for i in range(28):
                x = 14+9*i+4*layer
                if y >= base-(14*i+5*layer)%13:
                    span(x,x+8,solid(*ink))
    else:
        span(0,256,solid(14,16,43))

    # Office slabs, shaded on the street side and rim-lit on the return.
    def tower(x, w, top, bottom, layer, crown=0):
        if y < top-crown:
            return
        shadow, glass = [((116,50,84), (243,119,71)), ((59,34,79),(185,63,78)),
                         ((28,23,59), (119,46,83)), ((14,16,43),(54,33,74))][layer]
        side = 1 if x+w/2 < 152 else -1
        if y < top:
            x += w*.18
            w *= .64
        t = min(1,max(0,(y-top)/(bottom-top)))
        span(x,x+w,blend(shadow,(16,15,43),t*.43))
        start = x+w*.75 if side == 1 else x
        span(start,start+w*.25,blend(glass,shadow,t))
        edge = x+w if side == 1 else x
        span(edge-.8,edge+.8,blend((255,168,89),glass,t))
        row = (y-top)/(2.8+.85*layer)
        if y < bottom and row > 0 and row%1 < .32:
            for j in range(3):
                if (int(row)*47+j*29+x*3+int(row)**2*5)%31 < 10:
                    q = x+w*(.09+.21*j+(.25 if side == -1 else 0))
                    span(q,q+.12*w,blend((255,183,107),glass,.21+.5*t))

    for spec in [(105,23,133,166,0,3),(125,11,145,164,0,2),(161,18,142,165,0),
                 (81,28,114,178,1,4),(172,24,122,179,1,5),(94,21,152,176,1),
                 (49,31,98,193,2,8),(76,20,141,189,2,3),(188,32,102,196,2,7),
                 (9,44,65,225,3,11),(211,38,76,224,3,8),(39,32,160,204,3,6),
                 (176,39,168,203,3,3)]:
        tower(*spec)

    if y >= horizon:
        # A single luminous S, deliberately wide enough to survive at 32 px.
        u = (y-horizon)/(236-horizon)
        center = 146-18*u-25*(1-4*(u-.5)**2)*(1-2*u)*3.5
        half = 3+47*u*u
        mask = 9+162*u
        span(center-mask,center+mask,blend((86,45,84),(14,16,43),min(1,u*1.4)))
        span(center-1.28*half,center+1.32*half,blend((170,59,78),(42,25,62),u))
        span(center-half,center+half,blend((255,185,80),(242,56,64),u))
        span(center-.85*half,center+.85*half,blend((255,252,180),(255,118,63),u))
        span(center-.62*half,center+.58*half,blend((255,157,61),(81,28,72),u))
        span(center-.42*half,center-.22*half,blend((255,252,176),(254,75,54),u))
        span(center+.38*half,center+.52*half,blend((255,236,167),(255,188,84),u))

    # The dart retains the series silhouette. Cool reflected sky on its keel,
    # warm light on the lower fold, white enamel along the upper edge.
    if y >= 127 or y < 45:
        return rgba
    nose = (200, 45)
    polygon(blend((80,76,137),(34,28,74),y/150), [(93,88),(102,125),nose])
    polygon(blend((255,255,254),(255,231,218),y/150), [(52,70),(94,94),nose])
    polygon(blend((254,218,198),(255,252,225),y/150), [(105,100),(138,116),nose])
    polygon(blend((169,101,129),(225,114,88),y/150), [(105,100),(102,125),(121,108)])
    polygon(solid(255,255,255), [(52,70),(94,91),nose])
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
