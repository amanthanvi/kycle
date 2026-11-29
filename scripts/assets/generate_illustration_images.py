#!/usr/bin/env python3
"""Draw the pictures embedded in resources/svg-illustrations and write them into the SVGs.

Every `<image data-artwork="...">` gets an original picture drawn by this script, so the project owns
every pixel it ships. The picture is drawn at the pixel size its largest native view needs (the root's
`data-raster-width` over its `width`, times the scales of its ancestors and of any `<use>` that shows
it), encoded as JPEG, and stored in the image's data URI. Output is deterministic for a given Pillow
version, so rerunning leaves the SVGs unchanged. Run scripts/assets/compile_illustrations.py afterwards.
"""
import argparse, base64, io, math, random, re
from pathlib import Path
from xml.etree import ElementTree as E
from PIL import Image, ImageDraw, ImageFilter

SUPERSAMPLE = 4
NS = '{http://www.w3.org/2000/svg}'
XLINK = '{http://www.w3.org/1999/xlink}href'


def vertical_gradient(size, stops):
    """`stops` are (position 0..1, (r, g, b)) pairs, top to bottom."""
    (w, h) = size
    column = Image.new('RGB', (1, h))
    for y in range(h):
        t = y / max(h - 1, 1)
        (p0, c0), (p1, c1) = next(((a, b) for (a, b) in zip(stops, stops[1:]) if a[0] <= t <= b[0]), (stops[-2], stops[-1]))
        k = (t - p0) / (p1 - p0) if p1 > p0 else 0
        column.putpixel((0, y), tuple(round(c0[i] + (c1[i] - c0[i]) * k) for i in range(3)))
    return column.resize((w, h))


def overlay(base, draw_layer, blur=0):
    layer = Image.new('RGBA', base.size, (0, 0, 0, 0))
    draw_layer(ImageDraw.Draw(layer))
    if blur:
        layer = layer.filter(ImageFilter.GaussianBlur(blur))
    base.alpha_composite(layer)


def landscape(w, h):
    """A snow-capped mountain over a lake at dawn, with a blossoming branch in the corner."""
    image = vertical_gradient((w, h), [(0, (126, 178, 226)), (0.45, (190, 214, 236)), (0.62, (250, 222, 204)), (1, (250, 222, 204))]).convert('RGBA')
    horizon = 0.64 * h
    shore = horizon + 0.035 * h
    peak = (0.6 * w, 0.13 * h)
    half_base = min(1.35 * h, 0.44 * w)
    sun = (0.84 * w, 0.24 * h)
    overlay(image, lambda d: d.ellipse(circle(sun, 0.2 * h), fill=(255, 240, 214, 110)), blur=0.06 * h)
    overlay(image, lambda d: d.ellipse(circle(sun, 0.1 * h), fill=(255, 248, 230, 255)))
    depth = lambda yy: (yy - peak[1]) / (horizon - peak[1])
    edge = lambda yy, side: peak[0] - half_base * depth(yy) ** (1.25 / 0.9) if side < 0 else peak[0] + 1.1 * half_base * depth(yy) ** (1.2 / 0.95)
    snow_line = peak[1] + 0.34 * (horizon - peak[1])

    def mountain(mirror=lambda y: y):
        ys = [peak[1] + (horizon - peak[1]) * (i / 24) for i in range(25)]
        return [(edge(y, -1), mirror(y)) for y in reversed(ys)] + [(edge(y, 1), mirror(y)) for y in ys[1:]]

    def shadow_side(mirror=lambda y: y):
        return [(peak[0], mirror(peak[1]))] + [p for p in mountain(mirror) if p[0] > peak[0]] + [(peak[0] + 0.15 * half_base, mirror(horizon))]

    def snow(mirror=lambda y: y):
        (left, right) = (edge(snow_line, -1), edge(snow_line, 1))
        teeth = [(left + (right - left) * i / 7, snow_line + (0.07 * h if i % 2 else -0.015 * h)) for i in range(1, 7)]
        return [(x, mirror(y)) for (x, y) in [(left, snow_line)] + teeth + [(right, snow_line), peak]]

    overlay(image, lambda d: d.polygon(mountain(), fill=(96, 118, 166, 255)))
    overlay(image, lambda d: d.polygon(shadow_side(), fill=(78, 98, 146, 255)))
    overlay(image, lambda d: d.polygon(snow(), fill=(247, 249, 252, 255)))
    rng = random.Random(7)
    hills = [(x, horizon - 0.05 * h - 0.04 * h * math.sin(x / w * 9 + 1) - 0.02 * h * rng.random()) for x in range(0, w + 1, max(1, w // 40))]
    overlay(image, lambda d: d.polygon([(0, horizon + 0.02 * h)] + hills + [(w, horizon + 0.02 * h)], fill=(86, 128, 132, 255)))

    def trees(d):
        x = 0.0
        while x < w:
            r = (0.03 + 0.025 * rng.random()) * h
            d.ellipse(circle((x, shore - 0.4 * r), r), fill=(52, 92, 86, 255))
            x += r * 1.3
        d.rectangle([0, shore - 0.012 * h, w, shore], fill=(52, 92, 86, 255))

    overlay(image, trees)
    lake = vertical_gradient((w, h - round(shore)), [(0, (150, 186, 214)), (1, (78, 120, 168))]).convert('RGBA')
    image.alpha_composite(lake, (0, round(shore)))
    reflect = lambda y: 2 * shore - y + 0.01 * h

    def reflection(d):
        d.polygon(mountain(reflect), fill=(92, 116, 168, 110))
        d.polygon(snow(reflect), fill=(240, 246, 252, 120))

    overlay(image, reflection, blur=0.012 * h)
    for i in range(6):
        y = shore + (h - shore) * (0.2 + 0.13 * i)
        x = w * rng.random()
        overlay(image, lambda d: d.line([(x - 0.25 * h, y), (x + 0.25 * h, y)], fill=(236, 244, 250, 120), width=max(1, round(0.012 * h))))
    blossom_branch(image, w, h, rng)
    return image


def blossom_branch(image, w, h, rng):
    bark = (92, 60, 58, 255)
    branch = [(-0.05 * h, 0.05 * h), (0.25 * h, 0.16 * h), (0.5 * h, 0.12 * h), (0.75 * h, 0.22 * h)]
    overlay(image, lambda d: d.line(branch, fill=bark, width=max(1, round(0.035 * h)), joint='curve'))
    overlay(image, lambda d: d.line([(0.3 * h, 0.15 * h), (0.42 * h, 0.32 * h)], fill=bark, width=max(1, round(0.022 * h))))
    pinks = [(246, 190, 206), (240, 164, 188), (252, 222, 231), (234, 146, 174)]
    centers = [(0.02, 0.1), (0.14, 0.04), (0.2, 0.22), (0.33, 0.08), (0.42, 0.3), (0.46, 0.18), (0.6, 0.1), (0.7, 0.25), (0.08, 0.26), (0.28, 0.27)]

    def flowers(d):
        for (cx, cy) in centers:
            for _ in range(4):
                p = ((cx + rng.uniform(-0.05, 0.05)) * h, (cy + rng.uniform(-0.05, 0.05)) * h)
                d.ellipse(circle(p, rng.uniform(0.035, 0.06) * h), fill=pinks[rng.randrange(len(pinks))] + (255,))
            d.ellipse(circle((cx * h, cy * h), 0.012 * h), fill=(250, 214, 120, 255))

    overlay(image, flowers)


def noodle_bowl(w, h):
    """A bowl of noodle soup seen from above, with egg, sliced pork, nori and spring onion."""
    image = vertical_gradient((w, h), [(0, (222, 200, 170)), (1, (204, 178, 146))]).convert('RGBA')
    rng = random.Random(11)
    overlay(image, lambda d: [d.line([(0, y), (w, y + 0.02 * h)], fill=(190, 160, 124, 60), width=max(1, round(0.006 * max(w, h)))) for y in [h * k / 9 for k in range(10)]])
    radius = max(0.44 * min(w, h), 0.3 * w)
    center = (0.5 * w, 0.5 * h)
    chopsticks = lambda d: [d.line([(center[0] + radius * 0.75 + o, center[1] - radius * 1.25), (center[0] + radius * 1.5 + o, center[1] + radius * 1.1)], fill=(176, 128, 84, 255), width=max(1, round(radius * 0.06))) for o in (0, radius * 0.2)]
    overlay(image, chopsticks)
    overlay(image, lambda d: d.ellipse(circle((center[0] + radius * 0.06, center[1] + radius * 0.08), radius * 1.02), fill=(90, 60, 40, 90)), blur=radius * 0.06)
    overlay(image, lambda d: d.ellipse(circle(center, radius), fill=(246, 241, 232, 255)))
    overlay(image, lambda d: d.ellipse(circle(center, radius * 0.95), outline=(64, 92, 140, 255), width=max(1, round(radius * 0.035))))
    broth = radius * 0.82
    for i in range(12, 0, -1):
        t = i / 12
        tone = tuple(round(a + (b - a) * t) for (a, b) in zip((236, 176, 96), (196, 120, 52)))
        overlay(image, lambda d: d.ellipse(circle(center, broth * t), fill=tone + (255,)))

    def noodles(d):
        for k in range(9):
            y0 = center[1] + broth * (0.05 + 0.08 * k) - broth * 0.15
            points = [(center[0] - broth * 0.85 + broth * 0.1 * i, y0 + broth * 0.05 * math.sin(i * 1.3 + k)) for i in range(12)]
            points = [p for p in points if math.dist(p, center) < broth * 0.92]
            if len(points) > 1:
                d.line(points, fill=(246, 222, 150, 255), width=max(1, round(broth * 0.045)), joint='curve')

    overlay(image, noodles)
    for (dx, dy, angle) in [(0.28, -0.3, 0), (0.48, -0.08, 0)]:
        p = (center[0] + broth * dx, center[1] + broth * dy)
        overlay(image, lambda d: d.ellipse(circle(p, broth * 0.26), fill=(214, 150, 120, 255)))
        overlay(image, lambda d: d.ellipse(circle(p, broth * 0.26), outline=(166, 92, 70, 255), width=max(1, round(broth * 0.04))))
        overlay(image, lambda d: d.ellipse(circle(p, broth * 0.11), fill=(236, 196, 172, 255)))
    for (dx, dy) in [(-0.38, -0.36), (-0.02, -0.5)]:
        p = (center[0] + broth * dx, center[1] + broth * dy)
        overlay(image, lambda d: d.ellipse([p[0] - broth * 0.2, p[1] - broth * 0.15, p[0] + broth * 0.2, p[1] + broth * 0.15], fill=(252, 248, 238, 255)))
        overlay(image, lambda d: d.ellipse(circle(p, broth * 0.09), fill=(244, 164, 44, 255)))
    nori = [(center[0] - broth * 0.95, center[1] - broth * 0.15), (center[0] - broth * 0.55, center[1] - broth * 0.35), (center[0] - broth * 0.35, center[1] + broth * 0.15), (center[0] - broth * 0.8, center[1] + broth * 0.4)]
    overlay(image, lambda d: d.polygon(nori, fill=(40, 56, 44, 255)))

    def onions(d):
        for _ in range(16):
            a = rng.uniform(0, 2 * math.pi)
            r = broth * math.sqrt(rng.uniform(0, 0.5))
            p = (center[0] + broth * 0.1 + r * math.cos(a), center[1] + broth * 0.25 + r * math.sin(a) * 0.7)
            d.ellipse(circle(p, broth * 0.05), outline=(92, 162, 72, 255), fill=(170, 214, 120, 255), width=max(1, round(broth * 0.02)))

    overlay(image, onions)
    return image


def circle(center, radius):
    return [center[0] - radius, center[1] - radius, center[0] + radius, center[1] + radius]


ARTWORK = {'landscape': landscape, 'noodle-bowl': noodle_bowl}


def render(kind, size):
    big = ARTWORK[kind](size[0] * SUPERSAMPLE, size[1] * SUPERSAMPLE)
    return big.convert('RGB').resize(size, Image.LANCZOS)


def encode(image):
    """Quality 82 with 4:2:0 chroma, as resources/svg-illustrations/README.md specifies."""
    data = io.BytesIO()
    image.save(data, 'JPEG', quality=82, subsampling=2, optimize=True)
    return data.getvalue()


def scale_of(transform):
    result = 1.0
    for (kind, args) in re.findall(r'(\w+)\(([^)]*)\)', transform or ''):
        n = [float(v) for v in re.findall(r'-?[\d.]+(?:e-?\d+)?', args)]
        if kind == 'scale':
            result *= max(abs(n[0]), abs(n[-1]))
        elif kind == 'matrix':
            result *= max(math.hypot(n[0], n[1]), math.hypot(n[2], n[3]))
    return result


def pixel_sizes(root):
    """Image element -> pixel size, from its largest on-screen scale across direct and `<use>` placements."""
    parent = {child: p for p in root.iter() for child in p}
    by_id = {e.get('id'): e for e in root.iter() if e.get('id')}
    density = float(root.get('data-raster-width')) / float(root.get('width'))

    def chain_scale(e):
        s = 1.0
        while e is not None:
            s *= scale_of(e.get('transform'))
            e = parent.get(e)
        return s

    def placements(e):
        ancestors = [e]
        while ancestors[-1] in parent:
            ancestors.append(parent[ancestors[-1]])
        if any(a.tag == NS + 'defs' for a in ancestors):
            for use in root.iter(NS + 'use'):
                target = by_id.get((use.get(XLINK) or use.get('href') or '')[1:])
                if target in ancestors:
                    inner = 1.0
                    for a in ancestors[:ancestors.index(target) + 1]:
                        inner *= scale_of(a.get('transform'))
                    yield inner * chain_scale(use)
        else:
            yield chain_scale(e)

    sizes = {}
    for image in root.iter(NS + 'image'):
        if image.get('data-artwork'):
            s = density * max(placements(image))
            sizes[image] = (round(float(image.get('width')) * s), round(float(image.get('height')) * s))
    return sizes


def update(svg):
    """Rewrite the data URIs in place, as text, so the rest of the optimized file stays byte-identical."""
    text = svg.read_text()
    root = E.fromstring(text.encode())
    sizes = list(pixel_sizes(root).items())
    tags = [m for m in re.finditer(r'<image\b[^>]*>', text) if 'data-artwork=' in m.group(0)]
    if len(tags) != len(sizes):
        raise ValueError(f'{svg.name}: cannot match <image> elements')
    for (match, (element, size)) in reversed(list(zip(tags, sizes))):
        uri = 'data:image/jpeg;base64,' + base64.b64encode(encode(render(element.get('data-artwork'), size))).decode()
        tag = re.sub(r'xlink:href="data:image/jpeg;base64,[^"]*"', f'xlink:href="{uri}"', match.group(0))
        text = text[:match.start()] + tag + text[match.end():]
    svg.write_text(text)
    return [(e.get('data-artwork'), s) for (e, s) in sizes]


def main():
    root = Path(__file__).resolve().parents[2]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, default=root / 'resources/svg-illustrations')
    args = parser.parse_args()
    for svg in sorted(args.source.glob('*.svg')):
        for (kind, size) in update(svg):
            print(f'{svg.name}: {kind} {size[0]}x{size[1]}')


if __name__ == '__main__':
    main()
