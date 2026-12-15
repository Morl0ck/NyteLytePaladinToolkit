"""Draws the Echo symbols (hammer, shield, sun): Media/Echo*.tga.

Original art, drawn here from shapes. Each symbol has an "empty" (dim stone
and bronze) and a "lit" (gold with a halo) picture, plus one soft glow for
three stacks. Run: python tools/make_echo_art.py [preview.png]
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


def hammer():
    m, cut = Image.new("L", (N, N), 0), Image.new("L", (N, N), 0)
    d, c = ImageDraw.Draw(m), ImageDraw.Draw(cut)
    poly(d, [(-.13, .1), (.13, .1), (.11, -.82), (-.11, -.82)])          # haft
    disc(d, 0, -.86, .17)                                                  # pommel
    poly(d, [(-.62, .92), (.62, .92), (.62, .2), (-.62, .2)])             # head
    poly(d, [(-.62, .92), (-.9, 1), (-.9, .12), (-.62, .2)])              # flared faces
    poly(d, [(.62, .92), (.9, 1), (.9, .12), (.62, .2)])
    for x in (-.55, .55):                                                  # bands
        poly(c, [(x - .035, .95), (x + .035, .95), (x + .035, .15), (x - .035, .15)])
    for a in range(4):                                                     # star on the head
        t = math.pi / 2 * a
        q = t + math.pi / 4
        tip = (.26 * math.cos(t), .56 + .26 * math.sin(t))
        l = (.07 * math.cos(q), .56 + .07 * math.sin(q))
        r = (.07 * math.cos(q - math.pi / 2), .56 + .07 * math.sin(q - math.pi / 2))
        poly(c, [tip, l, (0, .56), r])
    for y in (-.2, -.42, -.64):                                            # grip
        poly(c, [(-.16, y + .06), (.16, y - .02), (.16, y - .07), (-.16, y + .01)])
    return m, cut


def shield():
    m, cut = Image.new("L", (N, N), 0), Image.new("L", (N, N), 0)
    d, c = ImageDraw.Draw(m), ImageDraw.Draw(cut)

    def outline(k):
        pts = [(-.8, .72), (-.4, .8), (0, .98), (.4, .8), (.8, .72)]
        for i in range(13):                                                # curved sides to the tip
            t = i / 12
            pts.append((.8 * (1 - t ** 2.1), .72 - t * 1.7))
        for i in range(12, -1, -1):
            t = i / 12
            pts.append((-.8 * (1 - t ** 2.1), .72 - t * 1.7))
        return [(x * k, (y - .02) * k + .02) for x, y in pts]

    poly(d, outline(1))
    poly(c, outline(.86))
    inner = Image.new("L", (N, N), 0)
    i = ImageDraw.Draw(inner)
    poly(i, outline(.76))
    cut = ImageChops.subtract(cut, inner)
    c = ImageDraw.Draw(cut)
    poly(c, [(-.07, .72), (.07, .72), (.07, -.7), (-.07, -.7)])           # quartered
    poly(c, [(-.6, .27), (.6, .27), (.6, .13), (-.6, .13)])
    disc(c, 0, .2, .27)
    boss = ImageDraw.Draw(cut)
    disc(boss, 0, .2, .18, 0)
    return m, cut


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


def main():
    os.makedirs(OUT, exist_ok=True)
    art = {}
    for name, shape in (("Hammer", hammer()), ("Shield", shield()), ("Sun", sun())):
        for lit in (False, True):
            im = render(shape, lit)
            art[name, lit] = im
            im.save(os.path.join(OUT, f"Echo{name}{'Lit' if lit else 'Empty'}.tga"))
    g = glow()
    g.save(os.path.join(OUT, "EchoGlow.tga"))
    print("wrote", len(art) + 1, "textures")
    if len(sys.argv) > 1:
        s = 128
        pre = Image.new("RGBA", (4 * (3 * 84 + 60), 170), (38, 34, 48, 255))
        for n in range(4):
            x0 = n * (3 * 84 + 60) + 20
            if n == 3:
                big = g.resize((330, 170))
                pre.alpha_composite(big, (x0 - 18, 0))
            for i, name in enumerate(("Hammer", "Shield", "Sun")):
                pre.alpha_composite(art[name, i < n], (x0 + i * 84, 21))
        pre.convert("RGB").save(sys.argv[1])


if __name__ == "__main__":
    main()
