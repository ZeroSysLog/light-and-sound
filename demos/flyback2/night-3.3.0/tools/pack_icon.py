"""FLYBACK II NIGHT. A folded wing above the after-dark traffic."""

from collections import Counter, defaultdict
from heapq import heappop, heappush
from math import ceil
from pathlib import Path
import struct
import sys
import zlib


def blend(a, b, t):
    return bytes(round(x + (y-x)*t) for x, y in zip(a, b)) + b"\xff"


def sky_color(y):
    stops = [(20,(8,11,37)), (67,(14,23,66)), (114,(31,63,137)),
             (143,(81,123,204)), (165,(238,155,194))]
    for (top, a), (bottom, b) in zip(stops, stops[1:]):
        if top <= y < bottom:
            return blend(a,b,(y-top)/(bottom-top))
    return bytes(4)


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

    # An upward view from above the paired traffic streams. The clear sky
    # grades into a thin wash of city light behind the distant silhouettes.
    def light(x0, v, size, core, rays=False):
        d = abs(y-v)
        if d > size*6:
            return
        if size > .83:
            # Mix with the actual pixel so the antenna remains thin against
            # a sky that is lighter than the steel below the beacon.
            a = max(0, int((x0-6*size)*scale))
            b = min(width, ceil((x0+6*size)*scale))
            for i in range(a,b):
                if not rgba[4*i+3]:
                    continue
                r = (((i+.5)/scale-x0)**2+d*d)**.5 / size
                if r<6:
                    k = (.84 if rays else .7)*(1-r/6)**2.8
                    rgba[4*i:4*i+4] = blend(rgba[4*i:4*i+3],core,k)
        if rays and d<size*3.6:
            span(x0-.21,x0+.21,solid(*core))
            if d<.21:
                span(x0-size*2.8,x0+size*2.8,solid(*core))
        if d < size:
            w = (size*size-d*d)**.5
            span(x0-w,x0+w,solid(*core))

    horizon = 165
    if y < horizon:
        span(0,256,sky_color(y))
        for i in range(103):
            v = 24+(i*9059%947)*.114
            if abs(v-y)<.74:
                x = 23+(i*1019%907)*.23
                size = .22+.48*((i*211%107)/107)**2
                light(x,v,size,(167,205,255) if i%3 else (255,229,194))
        for x,v,size in [(59,47,.96),(140,42,.96),(71,113,.92),(180,92,1.07),(218,71,.81)]:
            light(x,v,size,(170,223,255),True)
        for layer,base,ink in [(0,164,(68,96,167)), (1,168,(42,59,117))]:
            for i in range(26):
                x=13+10*i+4*layer
                top=base-(i*17+layer*5)%22
                if y>=top:
                    span(x,x+9,solid(*ink))
                    if int(y-top)%3==0 and (i*7+int(y)+layer)%5<2:
                        span(x+2,x+6,solid(255,188,154))
    else:
        span(0,256,solid(6,9,33))

    # Individually lit office floors, teal rim lights and red obstruction beacons.
    def tower(x,w,top,bottom,layer,crown=0):
        if y < top-crown:
            return
        side = 1 if x+w/2<146 else -1
        main,glass = [((40,56,113),(65,102,168)), ((19,30,75),(40,67,131)),
                      ((11,14,48),(24,39,84)), ((6,9,33),(16,24,62))][layer]
        t = min(1,max(0,(y-top)/(bottom-top)))
        if y<top:
            x+=w*.16
            w*=.68
        rim = (109,218,255) if side == 1 else (177,151,255)
        span(x,x+w,blend(main,(6,9,33),t*.66))
        start=x+w*.76 if side==1 else x
        span(start,start+w*.24,blend(glass,main,t))
        edge=x+w if side==1 else x
        span(edge-.56,edge+.56,blend(rim,glass,min(1,t*1.32)))
        if y<top and y>top-crown+.85:
            return
        if 0<=y-top<1.06 or y<top:
            span(x+1,x+w-1,blend(rim,glass,.22))
        floor=(y-top-2)/(2.7+.7*layer)
        row=int(floor)
        if y<bottom and floor>=0 and floor%1<.33:
            count=3+layer
            dx=w*.70/count
            shift=.04+(.24 if side==-1 else 0)
            for j in range(count):
                k=(row*47+j*29+int(x*3)+row**2*5)%37
                if k<17:
                    q=x+w*shift+j*dx
                    led=[(255,192,124),(129,219,255),(255,241,189),(95,152,251)][k%4]
                    span(q,q+.59*dx,blend(led,main,.08+.4*t+.17*(k%3)))
            if (row*9+int(x))%17<8:
                span(start+.04*w,start+.18*w,blend(rim,glass,.27+.5*t))

    for spec in [(107,19,134,165,0,3),(128,8,145,164,0,2),(160,12,141,165,0,5),
                 (78,27,121,180,1,5),(173,25,113,183,1,6),(93,19,149,184,1),
                 (49,30,109,198,2,6),(75,18,142,193,2,4),(188,33,125,199,2,4),
                 (10,44,84,210,3,9),(211,38,79,219,3,8),(37,31,158,207,3,4),
                 (176,39,167,201,3,3)]:
        tower(*spec)
    for x,v in [(43,75),(66,103),(183,107),(224,71),(166,136)]:
        if v-7<y<v:
            span(x-.34,x+.34,solid(37,48,96))
        light(x,v-7,.98,(255,87,104))
    for x,v,h,tone in [(60,129,27,(63,230,255)),(84,151,14,(255,151,102)),
                       (201,138,24,(255,72,148)),(222,108,10,(96,205,255)),
                       (29,106,10,(255,90,130)),(178,127,12,(132,206,255))]:
        if v<=y<v+h:
            span(x-3,x+3,blend((12,16,43),tone,.18))
            span(x-1.9,x+1.9,blend((12,16,43),tone,.52))
            if (y-v)%5<4.06:
                span(x-1.15,x+1.15,solid(*tone))
                span(x-.58,x+.58,blend(tone,(253,255,255),.57))

    if y>=horizon:
        # Light trails widen towards the foreground, with a faint reflection
        # on the pavement and a narrow, nearly white core.
        u=(y-horizon)/(236-horizon)
        center=145-15*u-27*(1-4*(u-.5)**2)*(1-2*u)*3.45
        half=3+48*u*u
        shoulder=7+149*u
        pavement = blend((28,37,87),(6,9,33),min(1,u*1.25))
        span(center-shoulder,center+shoulder,pavement)
        # Indirect light on each side fades rapidly outside the road.
        for side,tint in [(-1,(93,16,60)),(1,(21,52,106))]:
            for i in range(18,0,-1):
                x = center+side*half*(1.3+i*.055)
                if abs(x-center)<shoulder:
                    span(min(center,x),max(center,x),blend(pavement,tint,(1-i/18)**2))
        span(center-1.33*half,center+1.33*half,solid(32,35,80))
        span(center-1.23*half,center+1.23*half,solid(10,16,45))
        for side,base,glow,core in [(-1,(77,14,72),(255,43,79),(255,211,162)),
                                    (1,(22,61,143),(60,183,255),(229,255,255))]:
            def stripe(a,b,c):
                left=center+side*a*half
                right=center+side*b*half
                span(min(left,right),max(left,right),c)
            stripe(.04,1.15,solid(*base))
            stripe(.09,1.06,blend(base,glow,.32))
            stripe(.16,.99,blend(base,glow,.64))
            stripe(.20,.95,solid(*glow))
            stripe(.28,.41,solid(*core))
            stripe(.51,.66,blend(base,glow,.28))
            stripe(.74,.89,solid(*core))
            stripe(1.16,1.21,blend(glow,core,.37))
        span(center-.075*half,center+.075*half,solid(6,11,35))
        if (1./(.12+u))%1 < .41:
            span(center-.018*half,center+.018*half,solid(171,166,214))

    # Bright leading edge, reflected city light on the far wing and keel.
    if 42 <= y < 133:
        nose=(201,42)
        polygon(blend((126,165,241),(34,47,134),y/147),[(89,92),(99,132),nose])
        polygon(blend((82,166,255),(70,93,186),y/143),[(49,74),(91,98),nose])
        polygon(blend((244,254,255),(128,193,255),y/155),[(103,104),(138,122),nose])
        polygon(blend((255,193,213),(243,100,159),y/170),[(103,104),(99,132),(121,112)])
        polygon(blend((255,255,255),(211,235,255),y/137),[(49,74),(91,94),nose])
        polygon(solid(255,255,255),[(49,74),(91,92),nose])
        polygon(blend((254,254,255),(213,243,255),y/150),[(103,104),(138,119),nose])
        polygon(solid(255,255,255),[(132,116),(138,119),nose])
    return rgba


def chunk(key, data):
    return struct.pack(">I", len(data)) + key + data + struct.pack(">I", zlib.crc32(key+data))


def bitmap(size):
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
    return bytes(pixels)


def palette_for(counts, sky, size):
    # Keep every alpha level separate, then divide the group and RGB axis
    # with the greatest total squared error. An extra quarter row of weight
    # prevents the narrow gap between towers from losing its gradient.
    groups = defaultdict(list)
    weights = {}
    for c, n in counts.items():
        groups[c[3]].append(c)
        weights[c] = n + 1 + (size//4 if c in sky and n > size//32 else 0)

    heap = []
    def push(group):
        total = sum(weights[c] for c in group)
        center = bytearray()
        axes = []
        for k in range(3):
            mean = sum(weights[c]*c[k] for c in group)/total
            center.append(round(mean))
            axes.append((sum(weights[c]*(c[k]-mean)**2 for c in group), k, mean))
        error, k, mean = max(axes)
        center.append(group[0][3])
        heappush(heap, (-error, bytes(center), k, mean, group))

    for group in groups.values():
        push(group)
    while len(heap) < 256 and heap[0][0] < 0:
        _, _, k, mean, group = heappop(heap)
        push([c for c in group if c[k] <= mean])
        push([c for c in group if c[k] > mean])
    return sorted((entry[1] for entry in heap), key=lambda c: c[3])


def pattern(color, choices, sky):
    r, g, b, _ = color
    error, best = min(((r-x)**2 + (g-y)**2 + (b-z)**2, i) for i, (x,y,z,_) in choices)
    if not error or color not in sky:
        return bytes([best])*4

    # A repeated 2x2 pattern softens visible steps in the sky. Mix only
    # nearby colors and penalize contrast so bright lights stay distinct.
    x, y, z, _ = dict(choices)[best]
    score, other, amount = error, best, 0
    for i, (u, v, w, _) in choices:
        dx, dy, dz = u-x, v-y, w-z
        distance = dx*dx + dy*dy + dz*dz
        if not 0 < distance <= 25**2:
            continue
        dot = (r-x)*dx + (g-y)*dy + (b-z)*dz
        for n in (1, 2):
            t = n/4
            cost = error - 2*t*dot + t*t*distance + .06*t*distance
            if cost < score:
                score, other, amount = cost, i, n
    return bytes(other if n < amount else best for n in (0, 2, 3, 1))


def indexed(size, pixels):
    stride = 4*size + 1
    rows = [pixels[i+1:i+stride] for i in range(0, len(pixels), stride)]
    counts = Counter(row[i:i+4] for row in rows for i in range(0, 4*size, 4))
    sky = set()
    quality = min(4, 1024//size)
    for y in range(size):
        samples = [sky_color((y+(i+.5)/quality)*256/size) for i in range(quality)]
        if all(c[3] == 255 for c in samples):
            sky.add(bytes((sum(v)+quality//2)//quality for v in zip(*samples)))
    palette = palette_for(counts, sky, size)
    choices = defaultdict(list)
    for i, c in enumerate(palette):
        choices[c[3]].append((i, c))
    table = {c: pattern(c, choices[c[3]], sky) for c in counts}
    body = bytearray()
    for y, row in enumerate(rows):
        body.append(0)
        body.extend(table[row[4*x:4*x+4]][2*(y%2) + x%2] for x in range(size))
    rgb = b"".join(c[:3] for c in palette)
    alpha = bytes(c[3] for c in palette if c[3] < 255)
    return chunk(b"PLTE", rgb) + chunk(b"tRNS", alpha), body


def png(size):
    pixels = bitmap(size)
    # The 32 px pair shares the exact same artwork as the legacy RGB slot.
    palette, body = indexed(size, pixels) if size >= 64 else (b"", pixels)
    header = struct.pack(">IIBBBBB", size, size, 8, 3 if palette else 6, 0, 0, 0)
    encoded = zlib.compress(body, 9)
    if palette:
        # Smaller Huffman blocks suit the change from sky to streets.
        for mem in (4, 5):
            stream = zlib.compressobj(9, zlib.DEFLATED, 15, mem)
            packed = stream.compress(body) + stream.flush()
            if len(packed) < len(encoded):
                encoded = packed
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + palette
            + chunk(b"IDAT", encoded) + chunk(b"IEND", b""))


def make_icon():
    body = bytearray()
    def entry(key, data):
        body.extend(key + struct.pack(">I", len(data)+8) + data)

    # Finder decodes small legacy slots as planar RGB plus a separate mask.
    # Emit 128-byte literal packets in each plane for the native ICNS decoder.
    for key, mask, size in [(b"is32",b"s8mk",16),(b"il32",b"l8mk",32),(b"ih32",b"h8mk",48)]:
        rows = bitmap(size)
        stride = 4*size+1
        rgba = b"".join(rows[i+1:i+stride] for i in range(0,len(rows),stride))
        rgb = b"".join(rgba[k::4] for k in range(3))
        entry(key,b"".join(b"\x7f"+rgb[i:i+128] for i in range(0,len(rgb),128)))
        entry(mask,rgba[3::4])
    for key, size in ((b"ic11",32), (b"ic12",64), (b"ic07",128),
                      (b"ic08",256), (b"ic09",512), (b"ic10",1024)):
        entry(key,png(size))
    return b"icns" + struct.pack(">I", len(body)+8) + body


if __name__ == "__main__":
    Path(sys.argv[1]).write_bytes(make_icon())
