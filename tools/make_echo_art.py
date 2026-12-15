"""Draws the Echo art: Media/Echo*.tga.

Original art, drawn here from shapes: a sun, "empty" (dim stone) and "lit"
(gold with a halo), a soft round glow for three suns and a square one for
the icon look. Run: python tools/make_echo_art.py [preview.png]
"""
import math
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Media")
SIZE, SS = 128, 8          # final size, supersampling
N = SIZE * SS
C = N / 2


def p(x, y):
    """Symbol units (-1..1, y up) to pixels; the symbol fills ~62% so the halo fits."""
    k = N * 0.31
    return (C + x * k, C - y * k)


def poly(d, pts, fill=255):
    d.polygon([p(x, y) for x, y in pts], fill=fill)


def disc(d, x, y, r, fill=255):
    a, b = p(x - r, y + r), p(x + r, y - r)
    d.ellipse([a, b], fill=fill)


def sun():
    m, cut = Image.new("L", (N, N), 0), Image.new("L", (N, N), 0)
    d, c = ImageDraw.Draw(m), ImageDraw.Draw(cut)
    for k in range(16):
        a = math.pi / 8 * k + math.pi / 2
        r, w = (1.04, .13) if k % 2 == 0 else (.78, .10)
        poly(d, [(r * math.cos(a), r * math.sin(a)),
                 (.45 * math.cos(a + w * 1.5), .45 * math.sin(a + w * 1.5)),
                 (.45 * math.cos(a - w * 1.5), .45 * math.sin(a - w * 1.5))])
    disc(d, 0, 0, .47)
    disc(c, 0, 0, .40)
    disc(c, 0, 0, .33, 0)
    for k in range(4):                                                     # eight-point star inside
        a = math.pi / 2 * k + math.pi / 2
        for r, s, o in ((.27, .07, 0), (.17, .06, math.pi / 4)):
            t = a + o
            poly(c, [(r * math.cos(t), r * math.sin(t)),
                     (s * math.cos(t + math.pi / 4), s * math.sin(t + math.pi / 4)), (0, 0),
                     (s * math.cos(t - math.pi / 4), s * math.sin(t - math.pi / 4))])
    return m, cut


def gradient(top, bottom):
    g = Image.new("RGB", (1, N))
    for y in range(N):
        t = min(1, max(0, (y / N - .18) / .64))
        g.putpixel((0, y), tuple(int(a + (b - a) * t) for a, b in zip(top, bottom)))
    return g.resize((N, N))


def solid(color, alpha):
    im = Image.new("RGBA", (N, N), color + (0,))
    im.putalpha(alpha)
    return im


def render(shape, lit):
    mask, cut = shape
    grow = mask.filter(ImageFilter.GaussianBlur(SS * 1.6)).point(lambda v: 255 if v > 40 else 0)
    grow = grow.filter(ImageFilter.GaussianBlur(SS * .6))
    out = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    if lit:
        halo = mask.filter(ImageFilter.GaussianBlur(SS * 7)).point(lambda v: min(255, int(v * 1.25)))
        out.alpha_composite(solid((255, 190, 60), halo.point(lambda v: int(v * .75))))
        near = mask.filter(ImageFilter.GaussianBlur(SS * 2.5))
        out.alpha_composite(solid((255, 236, 170), near.point(lambda v: int(v * .8))))
        out.alpha_composite(solid((92, 48, 0), grow))
        face, groove = gradient((255, 250, 214), (255, 176, 38)), (150, 84, 8)
    else:
        out.alpha_composite(solid((0, 0, 0), grow.point(lambda v: int(v * .85))))
        face, groove = gradient((104, 98, 92), (58, 52, 48)), (26, 23, 21)
    body = face.convert("RGBA")
    body.putalpha(mask)
    out.alpha_composite(body)
    # light from above: a bright upper edge, a dark lower one
    up = ImageChops.subtract(mask, ImageChops.offset(mask, 0, SS * 2))
    down = ImageChops.subtract(mask, ImageChops.offset(mask, 0, -SS * 2))
    out.alpha_composite(solid((255, 255, 240) if lit else (150, 142, 132), up.point(lambda v: int(v * .7))))
    out.alpha_composite(solid((120, 60, 0) if lit else (14, 12, 11), down.point(lambda v: int(v * .55))))
    out.alpha_composite(solid(groove, ImageChops.multiply(cut, mask)))
    im = out.resize((SIZE, SIZE), Image.LANCZOS)
    if not lit:
        im.putalpha(im.getchannel("A").point(lambda v: int(v * .85)))
    return im


def glow():
    im = Image.new("RGBA", (SIZE, SIZE), (255, 206, 90, 0))
    for y in range(SIZE):
        for x in range(SIZE):
            r = math.hypot(x - 63.5, y - 63.5) / 63.5
            a = max(0, 1 - r) ** 1.8
            im.putpixel((x, y), (255, int(196 + 50 * a), int(80 + 120 * a), int(235 * a)))
    return im


def icon_glow():
    """A glowing rounded frame: the icon covers the middle 47%."""
    m = Image.new("L", (N, N), 0)
    d = ImageDraw.Draw(m)
    a, r = N * .265, N * .05
    d.rounded_rectangle([a, a, N - a, N - a], r, fill=255)
    out = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    for blur, color, gain in ((13, (255, 160, 30), 2.1), (7, (255, 196, 80), 1.7), (2.5, (255, 244, 200), 1.2)):
        soft = m.filter(ImageFilter.GaussianBlur(SS * blur)).point(lambda v, g=gain: min(255, int(v * g)))
        out.alpha_composite(solid(color, soft))
    return out.resize((SIZE, SIZE), Image.LANCZOS)


def main():
    os.makedirs(OUT, exist_ok=True)
    shape = sun()
    empty, lit, g, ig = render(shape, False), render(shape, True), glow(), icon_glow()
    for name, im in (("SunEmpty", empty), ("SunLit", lit), ("Glow", g), ("IconGlow", ig)):
        im.save(os.path.join(OUT, f"Echo{name}.tga"))
    print("wrote 4 textures")
    if len(sys.argv) > 1:  # preview of both looks, laid out as in Modules/EchoDisplay.lua, at 3x
        z, w = 3, 400
        pre = Image.new("RGBA", (4 * w, 560), (38, 34, 48, 255))

        def put(im, cx, cy, width, height):
            im = im.resize((int(width * z), int(height * z)), Image.LANCZOS)
            pre.alpha_composite(im, (int(cx - width * z / 2), int(cy - height * z / 2)))

        for n in range(4):
            cx, cy = n * w + w // 2, 190
            if n == 3:
                put(g, cx, cy, 124, 106)
            for i in range(3):
                put(lit if i < n else empty, cx + (i - 1) * 24 * z, cy - (i - 1) * 15 * z, 44, 44)
            cy = 450
            if n:
                if n == 3:
                    put(ig, cx, cy, 74, 74)
                d = ImageDraw.Draw(pre)
                h = 15 * z
                if n > 1:
                    d.rectangle([cx - h - 6, cy - h - 6, cx + h + 5, cy + h + 5], fill=(255, 214, 92, 255))
                d.rectangle([cx - h, cy - h, cx + h - 1, cy + h - 1], fill=(120, 40, 16, 255))
        pre.convert("RGB").save(sys.argv[1])


if __name__ == "__main__":
    main()
