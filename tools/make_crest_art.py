"""Draws the Echo crest: Media/EchoCrest*.tga.

Original art, drawn here from shapes, all on the same canvas so the layers
line up: a dim stone crest, then what each Echo stack adds: the shield (rim,
and a grey field the game tints in the Seal's color), the wings, the weapon
(hammer, axe or sword, each also upside down: "Down").
The glow goes behind the full crest.
Run: python tools/make_crest_art.py [preview.png]
"""
import math
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Media")
SIZE, SS = 256, 4
N = SIZE * SS
K = N * 0.40                # one unit; the crest is about 2 wide and 1.35 high
PX = N / 128                # one pixel in the game (drawn 128 wide)

# Seal colors, as in Modules/EchoDisplay.lua (preview only).
TINT = {"Command": (255, 107, 31), "Righteousness": (255, 214, 77), "Justice": (77, 140, 255), "Fury": (230, 46, 56),
        "Light": (255, 255, 240), "Wisdom": (51, 217, 191)}


def p(x, y):
    return (N / 2 + x * K, N / 2 - y * K)


flipped = False             # draws upside down, but still lit from above
drop = 0                    # and this much lower


def mask(*polys):
    if flipped:
        polys = [[(x, .06 - drop - y) for x, y in pts] for pts in polys]
    m = Image.new("L", (N, N), 0)
    d = ImageDraw.Draw(m)
    for pts in polys:
        d.polygon([p(x, y) for x, y in pts], fill=255)
    return m


def flat(color, alpha):
    im = Image.new("RGBA", (N, N), color + (0,))
    im.putalpha(alpha)
    return im


def blur(m, px, gain=1.0):
    return m.filter(ImageFilter.GaussianBlur(PX * px)).point(lambda v: min(255, int(v * gain)))


def grow(m, px):
    return blur(m, px).point(lambda v: 255 if v > 50 else 0).filter(ImageFilter.GaussianBlur(PX * .25))


def relief(m, top, bottom, light, dark, edge, y0=-.75, y1=.65):
    """A raised metal piece: dark outline, vertical gradient, light from above."""
    g = Image.new("RGB", (1, N))
    for y in range(N):
        t = min(1, max(0, (y1 - (N / 2 - y) / K) / (y1 - y0)))
        g.putpixel((0, y), tuple(int(a + (b - a) * t) for a, b in zip(top, bottom)))
    out = flat(edge, grow(m, 1.0))
    face = g.resize((N, N)).convert("RGBA")
    face.putalpha(m)
    out.alpha_composite(face)
    o = int(PX * 1.1)
    out.alpha_composite(flat(light, ImageChops.subtract(m, ImageChops.offset(m, o // 2, o)).point(lambda v: int(v * .8))))
    out.alpha_composite(flat(dark, ImageChops.subtract(m, ImageChops.offset(m, -o // 2, -o)).point(lambda v: int(v * .6))))
    return out


GOLD = dict(top=(255, 244, 190), bottom=(226, 142, 28), light=(255, 255, 240), dark=(120, 62, 0), edge=(58, 30, 4))
IVORY = dict(top=(255, 255, 250), bottom=(236, 196, 120), light=(255, 255, 255), dark=(150, 96, 30), edge=(74, 42, 8))
STEEL = dict(top=(250, 252, 255), bottom=(150, 164, 190), light=(255, 255, 255), dark=(58, 66, 92), edge=(26, 28, 44))
LEATHER = dict(top=(150, 74, 44), bottom=(92, 40, 22), light=(206, 128, 84), dark=(40, 14, 6), edge=(34, 14, 8))
STONE = dict(top=(98, 95, 96), bottom=(50, 47, 50), light=(140, 134, 130), dark=(16, 15, 17), edge=(8, 8, 10))


def shield(s=1.0, cy=-.06):
    pts = [(-.40, .40), (-.20, .37), (0, .47), (.20, .37), (.40, .40)]
    for k in range(13):                                     # right side curving down to the point
        t = k / 12
        pts.append((.40 * (1 - t ** 2.3), .40 - t * 1.08))
    pts += [(-x, y) for x, y in reversed(pts[5:-1])]
    return [(x * s, (y - cy) * s + cy) for x, y in pts]


def feather(x, y, angle, length, width):
    a, pts = math.radians(angle), []
    for side in (1, -1):
        for k in range(13) if side == 1 else range(12, -1, -1):
            t = k / 12
            w = width * (.55 + .45 * min(1, t / .45)) * (1 if t < .72 else math.sqrt(max(0, 1 - ((t - .72) / .28) ** 2)))
            bend = .22 * length * t * t                      # tips sweep upwards
            pts.append((x + math.cos(a) * length * t - math.sin(a) * (side * w + bend),
                        y + math.sin(a) * length * t + math.cos(a) * (side * w + bend)))
    return pts


# Per wing, back to front: (root x, y, angle, length, width)
FEATHERS = [(.26, -.20, -24, .36, .070), (.28, -.10, -14, .48, .074), (.29, .00, -4, .59, .078), (.30, .10, 6, .68, .080),
            (.30, .21, 16, .75, .082)]
COVERTS = [(.26, -.08, -12, .26, .075), (.27, .05, 0, .32, .080), (.28, .19, 13, .37, .085)]


def wings(style):
    out = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    for group in (FEATHERS, COVERTS):
        for f in group:
            pts = feather(*f)
            out.alpha_composite(relief(mask(pts, [(-x, y) for x, y in pts]), **style))
    # clear of the shield in front
    keep = ImageChops.invert(mask(shield(1.05)))
    out.putalpha(ImageChops.multiply(out.getchannel("A"), keep))
    return out


def cross():
    """On the shield. Small enough to vanish behind every weapon: a layer can only be added, never taken away."""
    return [(-.030, -.30), (.030, -.30), (.040, .195), (.105, .185), (.105, .275), (.036, .265), (.034, .33), (-.034, .33),
            (-.036, .265), (-.105, .275), (-.105, .185), (-.040, .195)]


def box(x0, y0, x1, y1, c=0.0):
    return [(x0 + c, y0), (x1 - c, y0), (x1, y0 + c), (x1, y1 - c), (x1 - c, y1), (x0 + c, y1), (x0, y1 - c), (x0, y0 + c)]


def shaft(trim):
    out = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    out.alpha_composite(relief(mask(box(-.05, -.66, .05, .30, .015)), **trim))
    for y in (-.54, -.26, -.14) if flipped else (-.50, -.36, -.22):
        out.alpha_composite(relief(mask(box(-.066, y, .066, y + .035, .012)), **trim))         # grip
    out.alpha_composite(relief(mask([(0, -.80), (.085, -.70), (0, -.60), (-.085, -.70)]), **trim))
    if flipped:                                              # a collar hides the arms of the shield's cross
        c = .06 - drop - .23
        out.alpha_composite(relief(mask(box(-.125, c - .065, .125, c + .065, .04)), **trim))
        out.alpha_composite(relief(mask([(0, c + .05), (.05, c), (0, c - .05), (-.05, c)]), **STEEL))
    return out


def mirror(pts):
    return [(-x, y) for x, y in pts]


def curve(a, b, c, n=16):
    """A bend from a to c, pulled towards b."""
    return [tuple((1 - t) ** 2 * i + 2 * t * (1 - t) * j + t * t * k for i, j, k in zip(a, b, c))
            for t in (q / n for q in range(n + 1))]


def axe(head, trim):
    out = shaft(trim)
    def blade(edge, tip, top, low):
        return (curve((.05, .33 + low), (.20, .33 + low), (tip, .33 + top)) + curve((tip, .33 + top), (edge, .33), (tip, .33 - top))
                + curve((tip, .33 - top), (.20, .33 - low), (.05, .33 - low)))
    outer, inner = blade(.60, .37, .36, .11), blade(.42, .30, .25, .06)
    out.alpha_composite(relief(mask(outer, mirror(outer)), **head))
    out.alpha_composite(relief(mask(inner, mirror(inner)), **{**head, "top": (196, 206, 226), "bottom": (122, 134, 164)}))
    out.alpha_composite(relief(mask(box(-.085, .16, .085, .50, .03)), **trim))                 # band
    out.alpha_composite(relief(mask([(0, .74), (.06, .50), (-.06, .50)]), **head))             # spike
    out.alpha_composite(relief(mask([(0, .43), (.045, .33), (0, .23), (-.045, .33)]), **head))
    return out


def sword(head, trim):
    """Point down, the way a crusader rests on it."""
    out = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    blade = [(-.125, .40), (.125, .40), (.105, -.60), (0, -.90), (-.105, -.60)]
    out.alpha_composite(relief(mask(blade), **head))
    # ground to a ridge: the half away from the light is darker
    out.alpha_composite(flat((92, 104, 138), mask([(0, .40), (.100, .40), (.082, -.59), (0, -.84)]).point(lambda v: int(v * .55))))
    out.alpha_composite(flat((255, 255, 255), mask([(-.012, .40), (.006, .40), (.004, -.80), (0, -.84)]).point(lambda v: int(v * .9))))
    out.alpha_composite(relief(mask(box(-.062, .50, .062, .80, .012)), **LEATHER))
    for y in (.555, .635, .715):
        out.alpha_composite(relief(mask(box(-.070, y, .070, y + .022, .008)), **trim))
    arm = [(0, .53), (.26, .50), (.36, .56), (.43, .47), (.36, .37), (.26, .41), (0, .37)]
    out.alpha_composite(relief(mask(arm, mirror(arm)), **trim))                                # guard
    out.alpha_composite(relief(mask([(0, .56), (.10, .45), (0, .31), (-.10, .45)]), **trim))
    out.alpha_composite(relief(mask([(0, .51), (.052, .45), (0, .38), (-.052, .45)]), **head))
    out.alpha_composite(relief(mask([(0, .97), (.095, .87), (0, .77), (-.095, .87)]), **trim)) # pommel
    return out


def hammer(head, trim):
    out = shaft(trim)
    out.alpha_composite(relief(mask(box(-.25, .16, .25, .50, .04)), **head))                   # head
    faces = [box(.22, .11, .36, .55, .045)]
    faces.append(mirror(faces[0]))
    out.alpha_composite(relief(mask(*faces), **head))
    out.alpha_composite(relief(mask(box(-.085, .12, .085, .54, .03)), **trim))                 # band
    out.alpha_composite(relief(mask([(0, .66), (.07, .55), (-.07, .55)]), **trim))
    out.alpha_composite(relief(mask([(0, .43), (.045, .33), (0, .23), (-.045, .33)]), **head))
    return out


def lit(im, color=(255, 196, 70), px=4.5, gain=.8):
    """Puts a soft light behind a piece."""
    out = flat(color, blur(im.getchannel("A"), px, gain))
    out.alpha_composite(flat((255, 238, 180), blur(im.getchannel("A"), px * .35, gain * .7)))
    out.alpha_composite(im)
    return out


def ring():
    return ImageChops.subtract(mask(shield()), mask(shield(.82)))


def draw():
    parts = {}
    rim = relief(ring(), **GOLD)
    parts["Rim"] = lit(rim)                                 # around a spell icon: no cross
    parts["Mask"] = flat((255, 255, 255), mask(shield(.86)))  # cuts the icon to the shield
    rim.alpha_composite(relief(mask(cross()), **GOLD))
    parts["Shield"] = lit(rim)
    field = relief(mask(shield(.86)), top=(255, 255, 255), bottom=(120, 120, 120), light=(255, 255, 255), dark=(60, 60, 60),
                   edge=(30, 30, 30))
    parts["Field"] = field
    parts["Wings"] = lit(wings(IVORY))
    global flipped, drop
    for name, weapon, flip in (("Hammer", hammer, False), ("HammerDown", hammer, True), ("Axe", axe, False), ("AxeDown", axe, True),
                               ("Sword", sword, True), ("SwordDown", sword, False)):
        flipped, drop = flip, .24 if name.endswith("Down") and flip else 0
        parts[name] = lit(weapon(STEEL, GOLD), px=5.5, gain=1.0)
    flipped, drop = False, 0
    empty = relief(mask(shield(.86)), **{**STONE, "top": (60, 58, 62), "bottom": (30, 28, 32)})
    empty.alpha_composite(relief(ring(), **STONE))
    empty.alpha_composite(relief(mask(cross()), **STONE))
    empty.putalpha(empty.getchannel("A").point(lambda v: int(v * .8)))
    parts["Empty"] = empty
    parts = {k: v.resize((SIZE, SIZE), Image.LANCZOS) for k, v in parts.items()}
    parts["Glow"] = rays()
    return parts


def rays():
    """Soft light with rays, brightest behind the hammer's head."""
    im, c = Image.new("RGBA", (SIZE, SIZE)), SIZE / 2 - .5
    for y in range(SIZE):
        for x in range(SIZE):
            dx, dy = x - c, y - c
            r, a = math.hypot(dx, dy) / c, math.atan2(dy, dx)
            ray = .55 + .45 * max(0, math.cos(a * 12)) ** 3 * (.75 + .25 * math.cos(a * 4))
            v = max(0, 1 - r) ** 1.5 * ray
            im.putpixel((x, y), (255, int(200 + 45 * v), int(90 + 110 * v), int(230 * v)))
    return im


def tinted(im, color):
    r, g, b, a = im.split()
    return Image.merge("RGBA", [c.point(lambda v, q=q: v * q // 255) for c, q in zip((r, g, b), color)] + [a])


def main():
    parts = draw()
    for name, im in parts.items():
        im.save(os.path.join(OUT, f"EchoCrest{name}.tga"))
    print("wrote %d textures" % len(parts))
    if len(sys.argv) > 1:
        z, w, h = 3, 420, 400
        pre = Image.new("RGB", (4 * w, 2 * h + 170), (52, 64, 44))

        def put(im, cx, cy, size, add=False):
            im = im.resize((int(size), int(size)), Image.LANCZOS)
            at = (int(cx - size / 2), int(cy - size / 2))
            if add:
                spot = pre.crop(at + (at[0] + int(size), at[1] + int(size)))
                light = Image.new("RGB", im.size)
                light.paste(im, (0, 0), im.getchannel("A"))
                pre.paste(ImageChops.add(spot, light), at)
            else:
                pre.paste(im, at, im)

        def crest(cx, cy, n, tint, zoom, weapon="Hammer"):
            s = 128 * zoom
            if n == 3:
                put(parts["Glow"], cx, cy, 170 * zoom, True)
            put(parts["Empty"], cx, cy, s)
            if n > 1:
                put(parts["Wings"], cx, cy, s)
            if n:
                put(tinted(parts["Field"], tint), cx, cy, s)
                put(parts["Shield"], cx, cy, s)
            if n == 3:
                put(parts[weapon], cx, cy, s)

        for n in range(4):
            crest(w * n + w // 2, h // 2, n, TINT["Command"], z)
            crest(w * n + w // 2, h + h // 2, 3, list(TINT.values())[n], z, ("Hammer", "Axe", "Sword", "Axe")[n])
            crest(w * n + w // 2, 2 * h + 85, n, TINT["Righteousness"], 1)      # real size
        pre.save(sys.argv[1])


if __name__ == "__main__":
    main()
