#!/usr/bin/env python3
"""Generate a purpose-aware PreferenceLoader icon set using Python's standard library.

A supplied image can be used with Pillow, but the default icon needs no packages.
"""
import hashlib
import math
import struct
import zlib
from pathlib import Path

SIZE = 174  # Shared master: 6x/3x/2x of the 29/58/87 px outputs.
FILES = {"icon.png": 29, "icon@2x.png": 58, "icon@3x.png": 87}
MOTIF_PALETTES = {
    "link": (239, 127, 65),
    "mic": (54, 147, 211),
    "keyboard": (48, 129, 215),
    "battery": (45, 158, 105),
    "wifi": (47, 145, 211),
    "sliders": (183, 70, 153),
}


def capsule(x, y, x1, y1, x2, y2, radius):
    dx, dy = x2-x1, y2-y1
    t = max(0., min(1., ((x-x1)*dx+(y-y1)*dy)/(dx*dx+dy*dy)))
    return math.hypot(x-x1-t*dx, y-y1-t*dy) <= radius


def round_rect(x, y, width, height, radius):
    dx = abs(x)-width/2+radius
    dy = abs(y)-height/2+radius
    return math.hypot(max(dx, 0), max(dy, 0))+min(max(dx, dy), 0) <= radius


def motif_for(text):
    text = text.lower()
    for keys, name in ((('url', 'link', 'share', '链接', '分享', '跳转'), 'link'),
                       (('voice', 'mic', 'speech', '语音', '话筒'), 'mic'),
                       (('keyboard', 'input', '键盘', '输入'), 'keyboard'),
                       (('battery', 'power', '电池', '电源'), 'battery'),
                       (('wifi', 'wi-fi', 'network', '网络', '无线'), 'wifi')):
        if any(key in text for key in keys):
            return name
    return 'sliders'


def glyph(x, y, motif):
    x = x*2 - 174
    y = y*2 - 174
    if motif == 'link':
        # Two diagonal loops and a join: a chain link, not a text glyph.
        u, v = (x-y)/math.sqrt(2), (x+y)/math.sqrt(2)
        loops = any(round_rect(u-c, v, 112, 62, 30) and
                    not round_rect(u-c, v, 79, 32, 15) for c in (-43, 43))
        return loops or (abs(u) < 38 and abs(v) < 9)
    if motif == 'mic':
        return (round_rect(x, y+27, 53, 109, 25) or
                (y > 25 and y < 91 and abs(math.hypot(x, y-26)-66) < 10) or
                round_rect(x, y-91, 12, 45, 6) or
                round_rect(x, y-116, 78, 13, 6))
    if motif == 'keyboard':
        return (round_rect(x, y, 174, 120, 19) and not round_rect(x, y, 148, 94, 10)) or any(
            round_rect(x-c, y-r, 23 if r < 12 else 75, 12, 5)
            for r, centers in ((-30, (-49, -16, 17, 50)), (1, (-49, -16, 17, 50)),
                               (32, (0,))) for c in centers)
    if motif == 'battery':
        body = round_rect(x+8, y, 168, 103, 17) and not round_rect(x+8, y, 145, 78, 8)
        return body or round_rect(x-90, y, 14, 41, 5) or round_rect(x+30, y, 100, 52, 7)
    if motif == 'wifi':
        radius = math.hypot(x, y-62)
        return (y < 58 and y < 62 and any(abs(radius-r) < 8 for r in (70, 112, 155))) or (radius < 16)
    return (any(round_rect(x, y-row, 164, 12, 6) for row in (-55, 0, 55)) or
            any(math.hypot(x-c, y-r) <= 19 for c, r in ((-37, -55), (42, 0), (-15, 55))))


def default_master(name, display, description):
    motif = motif_for(' '.join((name, display, description)))
    palette = MOTIF_PALETTES[motif]
    raw = bytearray(SIZE * SIZE * 4)
    for y in range(SIZE):
        for x in range(SIZE):
            idx = (y * SIZE + x) * 4
            if not round_rect(x-SIZE/2, y-SIZE/2, 155, 155, 32):
                continue
            shade = 1.18 - 0.37 * ((x+y)/(SIZE*2))
            raw[idx:idx+4] = bytes((min(255, round(c*shade)) for c in palette)) + b'\xff'
            if glyph(x, y, motif):
                raw[idx:idx+4] = b'\xff\xff\xff\xff'
    return bytes(raw), motif


def supplied_master(path):
    try:
        from PIL import Image, ImageDraw, ImageOps
    except ImportError as e:
        raise ValueError('custom image needs Pillow on the machine creating the project') from e
    path = Path(path)
    if not path.is_file() or path.stat().st_size > 25_000_000:
        raise ValueError('image must exist and be at most 25 MB')
    with Image.open(path) as src:
        if src.format not in ('PNG', 'JPEG', 'WEBP'):
            raise ValueError('custom icon must be PNG, JPEG or WebP')
        if src.width * src.height > 16_000_000:
            raise ValueError('image dimensions are too large')
        image = ImageOps.fit(src.convert('RGBA'), (SIZE, SIZE), getattr(Image, 'Resampling', Image).LANCZOS)
        mask = Image.new('L', (SIZE, SIZE))
        ImageDraw.Draw(mask).rounded_rectangle((10, 10, SIZE-11, SIZE-11), radius=32, fill=255)
        alpha = image.getchannel('A')
        image.putalpha(Image.frombytes('L', (SIZE, SIZE),
                                      bytes(a*b//255 for a, b in zip(alpha.tobytes(), mask.tobytes()))))
        return image.tobytes()


def downsample(master, side):
    ratio = SIZE//side
    pixels = bytearray()
    for oy in range(side):
        for ox in range(side):
            r = g = b = a = 0
            for dy in range(ratio):
                start = ((oy*ratio+dy)*SIZE + ox*ratio)*4
                for dx in range(ratio):
                    i = start+dx*4
                    alpha = master[i+3]
                    r += master[i]*alpha
                    g += master[i+1]*alpha
                    b += master[i+2]*alpha
                    a += alpha
            pixels.extend((round(r/a) if a else 0, round(g/a) if a else 0,
                           round(b/a) if a else 0, round(a/(ratio*ratio))))
    return bytes(pixels)


def png_bytes(pixels, side):
    def chunk(tag, data):
        return struct.pack('>I', len(data))+tag+data+struct.pack('>I', zlib.crc32(tag+data))
    stride = side*4
    data = b''.join(b'\x00'+pixels[y*stride:(y+1)*stride] for y in range(side))
    return (b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR', struct.pack('>IIBBBBB', side, side, 8, 6, 0, 0, 0))+
            chunk(b'IDAT', zlib.compress(data, 9))+chunk(b'IEND', b''))


def render_icon_set(directory, name, display, description, source=None):
    master, motif = (supplied_master(source), 'provided image') if source else default_master(name, display, description)
    directory = Path(directory)
    directory.mkdir(parents=True, exist_ok=True)
    for filename, side in FILES.items():
        (directory/filename).write_bytes(png_bytes(downsample(master, side), side))
    return motif


if __name__ == '__main__':
    import argparse
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('output')
    p.add_argument('--name', required=True)
    p.add_argument('--display', default='')
    p.add_argument('--description', default='')
    p.add_argument('--image', help='optional user-supplied image; needs Pillow')
    a = p.parse_args()
    print('Generated motif:', render_icon_set(a.output, a.name, a.display, a.description, a.image))
