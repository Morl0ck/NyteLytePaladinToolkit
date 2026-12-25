"""Draws the other Echo crests: Media/Echo<Emblem>*.tga (weapons and glow are the holy crest's).

Like the holy crest (make_crest_art.py): Empty (unlit), Field (grey, tinted in
the Seal's color), Shield (the lit center piece over it), Wings (what comes in
from the sides), and for the spell icon option Rim (the center without its own
sign) and Mask (the icon's shape).
Run: python tools/make_emblem_art.py [preview.png]
"""
import math
import os
import sys

from PIL import Image, ImageChops, ImageDraw

import make_crest_art as A
from make_crest_art import GOLD, IVORY, LEATHER, N, SIZE, STEEL, STONE, box, curve, flat, lit, mask, mirror, relief

FIRE = dict(top=(255, 238, 130), bottom=(238, 74, 12), light=(255, 255, 220), dark=(150, 26, 0), edge=(92, 18, 0))
RADIANT = dict(top=(255, 255, 238), bottom=(255, 190, 60), light=(255, 255, 255), dark=(196, 112, 10), edge=(120, 62, 4))
GREY = dict(top=(255, 255, 255), bottom=(135, 135, 135), light=(255, 255, 255), dark=(60, 60, 60), edge=(30, 30, 30))
DARK = {**STONE, "top": (60, 58, 62), "bottom": (30, 28, 32)}


def clear():
    return Image.new("RGBA", (N, N), (0, 0, 0, 0))


def stack(*layers):
    out = clear()
    for im in layers:
        out.alpha_composite(im)
    return out


def disc(r, cy=0.0, cx=0.0, n=72):
    return [(cx + r * math.sin(2 * math.pi * k / n), cy + r * math.cos(2 * math.pi * k / n)) for k in range(n)]


def hoop(outer, inner, cy=0.0):
    return ImageChops.subtract(mask(disc(outer, cy)), mask(disc(inner, cy)))


def star(points, r, inner, cy=0.0, turn=0.0):
    return [((r if k % 2 == 0 else inner) * math.sin(math.pi * k / points + turn),
             cy + (r if k % 2 == 0 else inner) * math.cos(math.pi * k / points + turn)) for k in range(points * 2)]


def flame(x, y, angle, length, width, sway=.16):
    """A tongue of fire: fat at the root, bending up, ending in a point."""
    a, pts = math.radians(angle), []
    for side in (1, -1):
        for k in range(17) if side == 1 else range(16, -1, -1):
            t = k / 16
            w = width * (1 - t) ** .75 * (.55 + 1.3 * t * (1 - t) + .45 * (1 - t))
            bend = sway * length * (t * t * 1.9 - .55 * math.sin(t * math.pi))
            pts.append((x + math.cos(a) * length * t - math.sin(a) * (side * w + bend),
                        y + math.sin(a) * length * t + math.cos(a) * (side * w + bend)))
    return pts


def pair(style, *shapes):
    """Each shape with its mirror image, one over the other."""
    out = clear()
    for pts in shapes:
        out.alpha_composite(relief(mask(pts, mirror(pts)), **style))
    return out


def lit_around(im, hole, *how, **kw):
    """lit(), but its light stays off the hole: the Seal's color shows there."""
    out = lit(im, *how, **kw)
    out.putalpha(ImageChops.multiply(out.getchannel("A"), ImageChops.invert(hole)))
    out.alpha_composite(im)
    return out


def stone(im, dim=.8):
    im = im.copy()
    im.putalpha(im.getchannel("A").point(lambda v: int(v * dim)))
    return im


# The five --------------------------------------------------------------------------------

def medallion():
    """Seal of Judgement: a sun-rayed seal, wings of holy fire."""
    cy = -.06
    rays = mask(star(12, .56, .40, cy))
    small = mask(star(12, .49, .40, cy, math.pi / 12))
    sign = mask(star(4, .27, .055, cy), star(4, .15, .05, cy, math.pi / 4))
    hole = mask(disc(.33, cy))
    beads = [disc(.022, cy + .385 * math.cos(k * math.pi / 8), .385 * math.sin(k * math.pi / 8), 16) for k in range(16)]

    def body(style, inner):
        out = stack(relief(small, **style), relief(rays, **style))
        out.putalpha(ImageChops.multiply(out.getchannel("A"), ImageChops.invert(mask(disc(.38, cy)))))
        return stack(out, relief(hoop(.44, .33, cy), **style), relief(mask(*beads), **inner))
    rim = body(GOLD, IVORY)
    tongues = [(.28, -.30, -14, .50, .085), (.32, -.20, 0, .62, .095), (.34, -.08, 13, .70, .10), (.34, .05, 27, .70, .10),
               (.30, .17, 43, .62, .09)]
    inner = [(.30, -.20, 0, .38, .05), (.33, -.08, 13, .44, .055), (.33, .05, 27, .44, .055)]
    fire = stack(pair(FIRE, *(flame(*t) for t in tongues)), pair(RADIANT, *(flame(*t) for t in inner)))
    return dict(Field=relief(mask(disc(.36, cy)), **GREY), Rim=lit_around(rim, hole),
                Shield=lit_around(stack(rim, relief(sign, **GOLD)), hole), Mask=flat((255, 255, 255), mask(disc(.345, cy))),
                Empty=stone(stack(relief(mask(disc(.36, cy)), **DARK), body(STONE, STONE), relief(sign, **STONE))),
                Wings=lit(fire, (255, 120, 20), 5, .8))


def wrath():
    """Avenging Wrath: a burning halo between great wings of light."""
    cy = .02
    licks = [flame(.30 * math.cos(a), cy + .30 * math.sin(a), math.degrees(a) + 38, .24, .055, .3)
             for a in (2 * math.pi * k / 12 for k in range(12))]
    ring, core = hoop(.33, .25, cy), hoop(.305, .275, cy)

    def halo(outer, band, line):
        return stack(relief(mask(*licks), **outer), relief(ring, **band), relief(core, **line))
    hole = mask(disc(.25, cy))                               # the middle stays open
    keep = ImageChops.invert(hole)
    rim = halo(FIRE, GOLD, IVORY)
    rim.putalpha(ImageChops.multiply(rim.getchannel("A"), keep))
    empty = halo(DARK, STONE, STONE)
    empty.putalpha(ImageChops.multiply(empty.getchannel("A"), keep))
    sign = relief(mask(star(4, .20, .04, cy)), **RADIANT)
    big = [(.24, -.26, -30, .50, .075), (.27, -.17, -16, .66, .080), (.29, -.07, -3, .78, .085), (.30, .03, 10, .86, .090),
           (.30, .13, 23, .90, .092), (.28, .22, 36, .86, .088)]
    mid = [(.25, -.15, -16, .38, .075), (.27, -.05, 0, .46, .080), (.28, .06, 15, .52, .085), (.27, .17, 31, .52, .085)]
    wings = stack(pair(RADIANT, *(A.feather(*f) for f in big)), pair(IVORY, *(A.feather(*f) for f in mid)))
    glow = flat((255, 255, 255), A.blur(mask(disc(.235, cy)), 1.5).point(lambda v: int(v * .92)))
    return dict(Field=glow, Rim=lit_around(rim, hole, (255, 130, 30)), Shield=lit_around(stack(rim, sign), hole, (255, 130, 30)),
                Mask=flat((255, 255, 255), mask(disc(.255, cy))), Empty=stone(empty), Wings=lit(wings, px=5.5, gain=.9))


def libram():
    """Libram of Vengeance: an open book, its pages flying."""
    def page(w, top, low, lift):
        return (curve((0, top - .05), (w * .45, top + lift), (w, top)) + curve((w, low), (w * .45, low + lift), (0, low - .05)))
    cover, block, leaf = page(.56, .30, -.42, .09), page(.52, .30, -.36, .11), page(.50, .315, -.325, .13)
    corners = [[(.56, .32), (.40, .335), (.56, .16)], [(.56, -.44), (.40, -.42), (.56, -.28)]]
    clasp = box(-.035, -.49, .035, .30, .012)
    lines = []
    for k in range(5):
        y = .20 - k * .10
        lines += [curve((.16, y + .055), (.28, y + .075), (.43, y + .02)) + curve((.43, y - .005), (.28, y + .05), (.16, y + .03))]
    sign = mask(star(4, .26, .05, -.03), star(4, .13, .045, -.03, math.pi / 4))
    plate, hole = mask(disc(.265, -.04)), mask(disc(.215, -.04))

    def book(leather, paper, metal, ink):
        text = flat(ink, mask(*lines, *(mirror(q) for q in lines)).point(lambda v: int(v * .7)))
        return stack(pair(leather, cover), pair(metal, *corners), pair(paper, block, leaf), text, relief(mask(clasp), **metal))
    whole = book({**LEATHER, "top": (160, 40, 34), "bottom": (92, 14, 14)}, IVORY, GOLD, (150, 96, 40))
    framed = stack(whole, relief(ImageChops.subtract(plate, hole), **GOLD))
    framed.putalpha(ImageChops.multiply(framed.getchannel("A"), ImageChops.invert(hole)))
    sheets, script = [], []
    for x, y, turn, w in ((.62, -.17, -20, .40), (.84, .10, 2, .36), (.62, .30, 24, .42)):
        a = math.radians(turn)

        def put(pts):
            return [(x + px * math.cos(a) - py * math.sin(a), y + px * math.sin(a) + py * math.cos(a)) for px, py in pts]
        h = w * .36
        sheets.append(put(curve((-w / 2, h), (-w * .1, h * 1.5), (w / 2, h * .8)) + curve((w / 2, -h), (-w * .1, -h * .4), (-w / 2, -h))))
        script += [put(curve((-w * .34, h * k + .012), (-w * .1, h * k + .055), (w * .36, h * k))
                       + curve((w * .36, h * k - .018), (-w * .1, h * k + .035), (-w * .34, h * k - .010))) for k in (.5, 0, -.5)]
    beams = [[(.10, y0), (.98, y1 + .05), (.98, y1 - .05)] for y0, y1 in ((.10, .52), (0, .10), (-.10, -.36))]
    light = flat((255, 214, 110), A.blur(mask(*beams, *(mirror(b) for b in beams)), 2.2).point(lambda v: int(v * .65)))
    return dict(Field=relief(mask(disc(.24, -.04)), **GREY), Rim=lit_around(framed, hole), Shield=lit_around(stack(framed, relief(sign, **GOLD)), hole),
                Mask=flat((255, 255, 255), mask(disc(.23, -.04))),
                Empty=stone(stack(book(DARK, STONE, STONE, (24, 22, 24)), relief(plate, **STONE), relief(hole, **DARK),
                                  relief(sign, **STONE))),
                Wings=stack(light, lit(stack(pair(IVORY, *sheets), flat((150, 96, 40), mask(*script, *(mirror(q) for q in script)).point(
                    lambda v: int(v * .6)))), px=3.5)))


def scales():
    """Scales of Justice: the weapon is the post of the balance."""
    cy = -.04
    sign, hole = mask(star(4, .20, .045, cy)), mask(disc(.23, cy))
    studs = [disc(.028, cy + .285 * math.cos(k * math.pi / 4), .285 * math.sin(k * math.pi / 4), 16) for k in range(8)]

    def seal(style, inner):
        return stack(relief(hoop(.34, .23, cy), **style), relief(mask(*studs), **inner))
    beam = curve((0, .27), (.42, .44), (.76, .24)) + curve((.76, .16), (.42, .31), (0, .13))
    scroll = disc(.055, .20, .78, 28)
    low = -.30
    chains = [[(.765, .17), (.795, .17), (x + .013, low), (x - .013, low)] for x in (.56, 1.0)]
    pan = [(.52, low + .02)] + curve((.52, low), (.78, low - .34), (1.04, low)) + [(1.04, low + .02)]
    lip = box(.50, low - .012, 1.06, low + .045, .015)
    coals = [flame(x, low + .02, 90 + d, h, .06, .12) for x, d, h in ((.68, 8, .20), (.88, -8, .20), (.78, 0, .29))]
    arms = stack(pair(GOLD, *chains), pair(FIRE, *coals), pair(GOLD, pan, lip, beam, scroll))
    rim = seal(GOLD, IVORY)
    return dict(Field=relief(mask(disc(.26, cy)), **GREY), Rim=lit_around(rim, hole),
                Shield=lit_around(stack(rim, relief(sign, **GOLD)), hole), Mask=flat((255, 255, 255), mask(disc(.245, cy))),
                Empty=stone(stack(relief(mask(disc(.26, cy)), **DARK), seal(STONE, STONE), relief(sign, **STONE))),
                Wings=lit(arms, px=3.5))


def helm():
    """Crusader's Helm: a great helm, eyes burning in the Seal's color.
    It sits low: the weapon rises behind it."""
    def low(*shapes):
        return mask(*([(x * .84, y * .84 - .26) for x, y in pts] for pts in shapes))

    half = curve((0, .50), (.22, .50), (.33, .38)) + [(.37, .10), (.36, -.22)] + curve((.36, -.22), (.26, -.40), (0, -.54))
    shell = low(half, mirror(half))
    slit = [(.055, .085), (.30, .125), (.315, .06), (.29, .015), (.055, .005)]
    eyes = low(slit, mirror(slit))
    band = [(.04, .135), (.375, .19), (.375, .125), (.315, .125), (.04, .085)]
    brow = [(0, .16), (.385, .21), (.385, .135), (0, .085)]
    cheek = [(0, .01), (.375, .02), (.372, -.055), (0, -.06)]
    nose = [(-.048, .50), (.048, .50), (.048, -.52), (0, -.55), (-.048, -.52)]
    holes = [disc(.020, y, x, 14) for y in (-.15, -.23, -.31) for x in (.12, .19)]
    crown = [(0, .54), (.24, .50), (.34, .38), (.34, .33), (.22, .44), (0, .475)]

    def head(steel, trim, hole):
        out = stack(relief(shell, **steel), relief(low(crown, mirror(crown)), **trim), relief(low(brow, mirror(brow)), **trim),
                    relief(low(cheek, mirror(cheek)), **trim), relief(low(nose), **trim),
                    flat(hole, low(*holes, *(mirror(h) for h in holes))))
        out.putalpha(ImageChops.multiply(out.getchannel("A"), ImageChops.invert(eyes)))
        return out
    lit_, dull = head(STEEL, GOLD, (26, 28, 44)), head(DARK, STONE, (10, 10, 12))
    up = [(.25, -.26, 2, .46, .070), (.26, -.19, 15, .62, .078), (.26, -.12, 28, .74, .084), (.25, -.04, 41, .78, .084)]
    short = [(.25, -.20, 8, .32, .065), (.26, -.12, 22, .40, .072), (.25, -.04, 38, .42, .072)]
    wings = stack(pair(IVORY, *(A.feather(*f) for f in up)), pair(GOLD, *(A.feather(*f) for f in short)))
    glow = flat((255, 255, 255), A.grow(eyes, 1.2))
    return dict(Field=glow, Shield=lit_around(lit_, eyes), Empty=stone(stack(flat((8, 8, 10), eyes), dull)), Wings=lit(wings))


EMBLEMS = dict(Medallion=medallion, Wrath=wrath, Libram=libram, Scales=scales, Helm=helm)


def draw():
    return {name: {k: v.resize((SIZE, SIZE), Image.LANCZOS) for k, v in fn().items()} for name, fn in EMBLEMS.items()}


def preview(path, art):
    base, z = A.draw(), 230
    pre = Image.new("RGBA", (z * 7 + 20, (z + 20) * len(art) + 20), (44, 52, 46, 255))
    for j, (name, p) in enumerate(art.items()):
        def crest(x, tint, n, weapon, size=z):
            im = Image.new("RGBA", (SIZE, SIZE))
            behind = name == "Helm" and n > 2
            for layer in ([base[weapon]] if behind else []) + ([p["Wings"]] if n > 1 else []) + (
                    [A.tinted(p["Field"], A.TINT[tint]), p["Shield"]] if n else [p["Empty"]]) + (
                    [base[weapon]] if n > 2 and not behind else []):
                im.alpha_composite(layer)
            y = 10 + j * (z + 20) + (z - size) // 2
            pre.alpha_composite(im.resize((size, size), Image.LANCZOS), (10 + x, y))
        for i, a in enumerate((("Command", 0, None), ("Command", 1, None), ("Justice", 1, None), ("Command", 2, None),
                               ("Command", 3, "Sword"), ("Justice", 3, "Hammer"))):
            crest(i * z, *a)
        crest(6 * z, "Command", 2, None, 100)
        crest(6 * z + 110, "Justice", 3, "Axe", 100)
    pre.convert("RGB").save(path)


if __name__ == "__main__":
    art = draw()
    for emblem, pieces in art.items():
        for piece, im in pieces.items():
            im.save(os.path.join(A.OUT, f"Echo{emblem}{piece}.tga"))
    print("wrote %d textures" % sum(map(len, art.values())))
    if len(sys.argv) > 1:
        preview(sys.argv[1], art)
