#!/usr/bin/env python3
"""Build the Fic Tracker icon from plain pixel math.

No third-party modules: only zlib, struct and math.

Design (MASTER_PROMPT.md):
  - rounded square, deep plum #5B2A5E
  - open book with cream pages #FFF6EC (left) and #F6E7D8 (right)
  - pink cover edge #E9A6B8
  - curved text lines on the left page #B98FB0
  - notched gold bookmark #F2B33D on the right page
  - flat, no words, no AO3 logo

Run from the project folder:
    python3 tool/make_icon.py

Every size is drawn at 4x and box-downsampled, so edges stay smooth.
"""

from __future__ import annotations

import math
import os
import struct
import zlib

# ---------------------------------------------------------------- palette ----

PLUM = (0x5B, 0x2A, 0x5E)
PLUM_DARK = (0x4A, 0x21, 0x4D)  # inner shadow line under the pages
CREAM_LEFT = (0xFF, 0xF6, 0xEC)
CREAM_RIGHT = (0xF6, 0xE7, 0xD8)
PINK = (0xE9, 0xA6, 0xB8)
TEXT_LINE = (0xB9, 0x8F, 0xB0)
GOLD = (0xF2, 0xB3, 0x3D)
CLEAR = (0, 0, 0, 0)

SS = 4  # supersampling factor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# ------------------------------------------------------------- geometry -----
# All coordinates are in a 1024 x 1024 box and scaled to each target size.

CORNER_RADIUS = 228.0

# Pink cover sits behind the pages and shows as a border.
COVER_LEFT = [(176, 330), (500, 392), (500, 742), (176, 692)]
COVER_RIGHT = [(848, 330), (524, 392), (524, 742), (848, 692)]

# Cream pages.
PAGE_LEFT = [(198, 352), (500, 404), (500, 724), (198, 674)]
PAGE_RIGHT = [(524, 404), (826, 352), (826, 674), (524, 724)]

# Pink spine in the middle.
SPINE = [(496, 396), (528, 396), (528, 736), (496, 736)]

# Gold bookmark with a V notch cut into the bottom edge.
BOOKMARK = [(650, 344), (740, 344), (740, 624), (695, 566), (650, 624)]

# Curved text lines on the left page: (x0, x1, y, sag, thickness)
TEXT_LINES = [
    (250, 452, 466, 7, 15),
    (250, 452, 516, 8, 15),
    (250, 452, 566, 7, 15),
    (250, 402, 616, 6, 15),
]


def scale_points(points, k):
    return [(x * k, y * k) for (x, y) in points]


# ------------------------------------------------------------- raster -------


def new_canvas(u):
    return bytearray(u * u * 4)


def fill_span(canvas, row_offset, u, x_from, x_to, rgb):
    a = max(0, int(math.floor(x_from)))
    b = min(u, int(math.ceil(x_to)))
    if b <= a:
        return
    rgba = bytes((rgb[0], rgb[1], rgb[2], 255))
    canvas[row_offset + a * 4: row_offset + b * 4] = rgba * (b - a)


def fill_rounded_square(canvas, u, radius, rgb):
    """Fill a rounded square that covers the whole canvas."""
    r = radius * (u / 1024.0)
    c = (u - 1) / 2.0
    for y in range(u):
        dy = abs(y + 0.5 - c)
        if dy <= (u / 2.0) - r:
            half = u / 2.0
        else:
            d = dy - ((u / 2.0) - r)
            if d > r:
                continue
            half = (u / 2.0) - r + math.sqrt(max(0.0, r * r - d * d))
        fill_span(canvas, y * u * 4, u, c - half, c + half + 0.5, rgb)


def fill_polygon(canvas, u, points, rgb):
    """Scanline fill of a convex or simple polygon."""
    n = len(points)
    if n < 3:
        return
    ys = [p[1] for p in points]
    row_from = max(0, int(math.floor(min(ys))))
    row_to = min(u - 1, int(math.ceil(max(ys))))
    for y in range(row_from, row_to + 1):
        yc = y + 0.5
        xs = []
        for i in range(n):
            x1, y1 = points[i]
            x2, y2 = points[(i + 1) % n]
            if (y1 <= yc < y2) or (y2 <= yc < y1):
                t = (yc - y1) / (y2 - y1)
                xs.append(x1 + t * (x2 - x1))
        if len(xs) < 2:
            continue
        xs.sort()
        row = y * u * 4
        for i in range(0, len(xs) - 1, 2):
            fill_span(canvas, row, u, xs[i], xs[i + 1], rgb)


def curved_line_polygon(x0, x1, y, sag, thickness, steps=18):
    """A slightly curved, rounded line, returned as a polygon."""
    top = []
    bottom = []
    half = thickness / 2.0
    for i in range(steps + 1):
        t = i / steps
        cx = x0 + (x1 - x0) * t
        cy = y + sag * math.sin(math.pi * t)
        top.append((cx, cy - half))
        bottom.append((cx, cy + half))
    # Round the two ends.
    for i in range(1, 10):
        ang = math.pi * (i / 10.0)
        bottom.append((x1 + half * math.sin(ang), y + half * math.cos(ang)))
        top.append((x0 - half * math.sin(ang), y + half * math.cos(ang + math.pi)))
    return top + bottom[::-1]


def draw_icon(u):
    """Render one square canvas of side u (already supersampled)."""
    k = u / 1024.0
    canvas = new_canvas(u)

    fill_rounded_square(canvas, u, CORNER_RADIUS, PLUM)

    # Pink cover, then cream pages on top.
    for poly in (COVER_LEFT, COVER_RIGHT):
        fill_polygon(canvas, u, scale_points(poly, k), PINK)
    for poly in (PAGE_LEFT, PAGE_RIGHT):
        fill_polygon(canvas, u, scale_points(poly, k), CREAM_LEFT if poly is PAGE_LEFT else CREAM_RIGHT)

    # Flat design: no shadow, the pink cover only shows as a border.
    fill_polygon(canvas, u, scale_points(SPINE, k), PINK)

    for (x0, x1, y, sag, thickness) in TEXT_LINES:
        fill_polygon(
            canvas,
            u,
            scale_points(curved_line_polygon(x0, x1, y, sag, thickness), k),
            TEXT_LINE,
        )

    fill_polygon(canvas, u, scale_points(BOOKMARK, k), GOLD)

    return canvas


def downsample(canvas, u, size):
    """Average SS x SS blocks down to `size` square pixels."""
    out = bytearray(size * size * 4)
    stride = u * 4
    step = u // size
    if step * size != u:
        raise ValueError('canvas size %d is not a multiple of %d' % (u, size))
    n = step * step
    for oy in range(size):
        src_rows = []
        base = oy * step * stride
        for i in range(step):
            start = base + i * stride
            src_rows.append(canvas[start:start + stride])
        o = oy * size * 4
        for ox in range(size):
            s = ox * step * 4
            end = s + step * 4
            r = g = b = a = 0
            for row in src_rows:
                for j in range(s, end, 4):
                    r += row[j]
                    g += row[j + 1]
                    b += row[j + 2]
                    a += row[j + 3]
            out[o] = r // n
            out[o + 1] = g // n
            out[o + 2] = b // n
            out[o + 3] = a // n
            o += 4
    return out


# --------------------------------------------------------------- output -----


def png_bytes(pixels, size):
    """RGBA PNG, filter 0 on every row."""
    raw = bytearray()
    stride = size * 4
    for y in range(size):
        raw.append(0)
        raw.extend(pixels[y * stride:(y + 1) * stride])

    def chunk(tag, data):
        body = tag + data
        return struct.pack('>I', len(data)) + body + struct.pack('>I', zlib.crc32(body) & 0xFFFFFFFF)

    header = struct.pack('>IIBBBBB', size, size, 8, 6, 0, 0, 0)
    return (b'\x89PNG\r\n\x1a\n'
            + chunk(b'IHDR', header)
            + chunk(b'IDAT', zlib.compress(bytes(raw), 9))
            + chunk(b'IEND', b''))


def dib_entry(pixels, size):
    """One 32-bit bottom-up DIB for the .ico file (widest compatibility)."""
    header = struct.pack('<IiiHHIIiiII', 40, size, size * 2, 1, 32, 0,
                         size * size * 4, 0, 0, 0, 0)
    rows = bytearray()
    stride = size * 4
    for y in range(size - 1, -1, -1):
        row = pixels[y * stride:(y + 1) * stride]
        # PNG data is RGBA, DIB wants BGRA.
        for x in range(0, stride, 4):
            rows.extend((row[x + 2], row[x + 1], row[x], row[x + 3]))
    mask_stride = ((size + 31) // 32) * 4
    return header + bytes(rows) + bytes(mask_stride * size)


def ico_bytes(images):
    """images: list of (size, pixels) for sizes 16..256."""
    count = len(images)
    header = struct.pack('<HHH', 0, 1, count)
    directory = bytearray()
    blobs = []
    offset = 6 + 16 * count
    for (size, pixels) in images:
        blob = dib_entry(pixels, size)
        directory.extend(struct.pack('<BBBBHHII',
                                     0 if size >= 256 else size,
                                     0 if size >= 256 else size,
                                     0, 0, 1, 32, len(blob), offset))
        offset += len(blob)
        blobs.append(blob)
    return header + bytes(directory) + b''.join(blobs)


def write(path, data):
    full = os.path.join(ROOT, path)
    os.makedirs(os.path.dirname(full), exist_ok=True)
    with open(full, 'wb') as fh:
        fh.write(data)
    print('%-58s %8d bytes' % (path, len(data)))
    return full


def render(size):
    u = size * SS
    return downsample(draw_icon(u), u, size)


def main():
    master = render(1024)
    write('assets/icon/icon_1024.png', png_bytes(master, 1024))

    mipmaps = {
        'mipmap-mdpi': 48,
        'mipmap-hdpi': 72,
        'mipmap-xhdpi': 96,
        'mipmap-xxhdpi': 144,
        'mipmap-xxxhdpi': 192,
    }
    for folder, size in mipmaps.items():
        pixels = render(size)
        write('android/app/src/main/res/%s/ic_launcher.png' % folder,
              png_bytes(pixels, size))

    ico_sizes = [16, 24, 32, 48, 64, 128, 256]
    images = [(size, render(size)) for size in ico_sizes]
    write('windows/runner/resources/app_icon.ico', ico_bytes(images))

    # Small helper for tests and docs, not needed by the app.
    preview = render(256)
    write('assets/icon/icon_256.png', png_bytes(preview, 256))


if __name__ == '__main__':
    main()
