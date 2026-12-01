"""Undamap icon — p4 (house line + heat arcs, no dot grid) tuned (v26).

p4 fixed: a house outline in soft grey-blue, three heat arcs inside it, no dot
grid, dark tile, nothing white, nothing translucent.

Each version changes one thing:
  q1 base     p4 itself
  q2 heavy    a heavier house line, arcs a step smaller
  q3 light    a thinner line, arcs larger
  q4 eaves    an overhanging roof, wider house
  q5 four     four arcs instead of three
  q6 sand     a warm sand line instead of grey-blue
"""
from pathlib import Path

from PIL import Image, ImageDraw

OUT = Path("docs/icon/v26-layered")
OUT.mkdir(parents=True, exist_ok=True)

N = 1024
MARGIN = 0.10

DARK_TOP = (32, 37, 49)
DARK_BOTTOM = (12, 15, 20)

LINE = (166, 175, 190)
LINE_WARM = (198, 178, 148)
STRONG = (34, 197, 108)
LIME = (140, 197, 62)
MID = (247, 190, 47)
WEAK = (240, 68, 64)


def dark_bg() -> Image.Image:
    img = Image.new("RGBA", (N, N), (0, 0, 0, 255))
    d = ImageDraw.Draw(img)
    for y in range(N):
        f = y / (N - 1)
        c = tuple(int(round(DARK_TOP[k] + (DARK_BOTTOM[k] - DARK_TOP[k]) * f)) for k in range(3))
        d.line([(0, y), (N, y)], fill=c + (255,))
    return img


def house_pts(apex, eave_l, eave_r, wall_l, wall_r, base) -> list:
    return [(eave_l[0] * N, eave_l[1] * N), (apex[0] * N, apex[1] * N),
            (eave_r[0] * N, eave_r[1] * N), (wall_r * N, eave_r[1] * N),
            (wall_r * N, base * N), (wall_l * N, base * N), (wall_l * N, eave_r[1] * N)]


def house_mask(pts, inset: float = 0.0) -> Image.Image:
    m = Image.new("L", (N, N), 0)
    if inset > 0:
        scaled = [((x / N + (0.5 - x / N) * inset) * N, (y / N + (0.5 - y / N) * inset) * N)
                  for x, y in pts]
    else:
        scaled = pts
    ImageDraw.Draw(m).polygon(scaled, fill=255)
    return m


def wedge(origin, r_in, r_out, a0, a1, clip) -> Image.Image:
    ox, oy = origin
    outer = Image.new("L", (N, N), 0)
    ImageDraw.Draw(outer).pieslice([(ox - r_out) * N, (oy - r_out) * N,
                                    (ox + r_out) * N, (oy + r_out) * N], a0, a1, fill=255)
    if r_in > 0:
        inner = Image.new("L", (N, N), 0)
        ImageDraw.Draw(inner).pieslice([(ox - r_in) * N, (oy - r_in) * N,
                                        (ox + r_in) * N, (oy + r_in) * N], a0, a1, fill=255)
        outer = Image.composite(outer, Image.new("L", (N, N), 0),
                                Image.eval(inner, lambda v: 255 - v))
    return Image.composite(outer, Image.new("L", (N, N), 0), clip)


def masks(kind: str) -> Image.Image:
    if kind == "square":
        return Image.new("L", (N, N), 255)
    m = Image.new("L", (N, N), 0)
    d = ImageDraw.Draw(m)
    if kind == "squircle":
        d.rounded_rectangle([0, 0, N - 1, N - 1], radius=int(0.30 * N), fill=255)
    else:
        d.ellipse([0, 0, N - 1, N - 1], fill=255)
    return m


def build(name, pts, line_colour, line_w, origin, rings) -> None:
    bg = dark_bg()
    fg = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    ImageDraw.Draw(fg).line(pts, fill=line_colour + (255,), width=line_w, joint="curve")
    clip = house_mask(pts, 0.028)
    for r_in, r_out, colour in rings:
        fg.paste(colour + (255,), (0, 0), wedge(origin, r_in, r_out, 270, 360, clip))

    d = OUT / name
    d.mkdir(parents=True, exist_ok=True)
    bg.save(d / "background.png")
    fg.save(d / "foreground.png")
    for kind in ("square", "squircle", "circle"):
        img = Image.alpha_composite(bg, fg)
        img.putalpha(masks(kind))
        img.save(d / f"preview-{kind}.png")
        img.resize((216, 216), Image.LANCZOS).save(d / f"preview-{kind}-216.png")

    assert bg.getchannel("A").getextrema() == (255, 255), name + ": bg transparency"
    bbox = fg.getbbox()
    m = int(MARGIN * N)
    assert bbox and bbox[0] >= m and bbox[1] >= m and bbox[2] <= N - m and bbox[3] <= N - m, \
        f"{name}: outside margin {bbox}"
    print(f"{name}: OK bbox={bbox}")


P = house_pts((0.500, 0.195), (0.165, 0.470), (0.835, 0.470), 0.205, 0.795, 0.800)
P_EAVES = house_pts((0.500, 0.205), (0.135, 0.455), (0.865, 0.455), 0.215, 0.785, 0.790)

R3 = [(0.085, 0.160, STRONG), (0.190, 0.265, MID), (0.295, 0.370, WEAK)]
O = (0.315, 0.742)


if __name__ == "__main__":
    build("q1-base", P, LINE, 20, O, R3)
    build("q2-heavy", P, LINE, 28, O, [(0.080, 0.145, STRONG), (0.175, 0.240, MID),
                                       (0.270, 0.335, WEAK)])
    build("q3-light", P, LINE, 13, O, [(0.090, 0.175, STRONG), (0.210, 0.295, MID),
                                       (0.330, 0.415, WEAK)])
    build("q4-eaves", P_EAVES, LINE, 22, (0.320, 0.730), R3)
    build("q5-four", P, LINE, 20, O, [(0.075, 0.135, STRONG), (0.165, 0.225, LIME),
                                      (0.255, 0.315, MID), (0.345, 0.405, WEAK)])
    build("q6-sand", P, LINE_WARM, 20, O, R3)

    names = ["q1-base", "q2-heavy", "q3-light", "q4-eaves", "q5-four", "q6-sand"]
    big, small, pad, cols, rows = 232, 54, 20, 3, 2
    w = pad + cols * (big + pad)
    h = pad + rows * (big + pad) + small + pad
    for label, colour in (("light", (246, 247, 248)), ("dark", (10, 11, 14))):
        canvas = Image.new("RGB", (w, h), colour)
        for i, n in enumerate(names):
            im = Image.open(OUT / n / "preview-squircle.png").convert("RGBA")
            r, c = divmod(i, cols)
            t = im.resize((big, big), Image.LANCZOS)
            canvas.paste(t, (pad + c * (big + pad), pad + r * (big + pad)), t)
        y = pad + rows * (big + pad)
        for i, n in enumerate(names):
            im = Image.open(OUT / n / "preview-squircle.png").convert("RGBA")
            s = im.resize((small, small), Image.LANCZOS)
            canvas.paste(s, (pad + i * (small + 14), y), s)
        canvas.save(OUT / f"sheet-v26-{label}.png")
    print("sheet ok")
