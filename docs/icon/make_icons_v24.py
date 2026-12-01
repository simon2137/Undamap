"""Undamap icon — r3 (three arcs) with one variable changed per version (v24).

The r3 skeleton is fixed: three concentric arcs opening from an origin, dark
gaps between them, the survey's heat colours from strong (inner) to weak
(outer), a dot grid, no centre dot, nothing translucent.

  t1 base      r3 as it is
  t2 air       wider gaps, thinner arcs
  t3 big       larger fan, origin nearer the corner
  t4 fine      a finer dot grid
  t5 soft      the same shape, colours desaturated a step
  t6 four      four arcs instead of three
"""
from pathlib import Path

from PIL import Image, ImageDraw

OUT = Path("docs/icon/v24-layered")
OUT.mkdir(parents=True, exist_ok=True)

N = 1024
MARGIN = 0.10

DARK_TOP = (32, 37, 49)
DARK_BOTTOM = (12, 15, 20)
GRID_LIGHT = (116, 126, 144)
GRID_DARK = (28, 34, 44)

STRONG = (34, 197, 108)
LIME = (140, 197, 62)
MID = (247, 190, 47)
ORANGE = (244, 124, 56)
WEAK = (240, 68, 64)

STRONG_S = (58, 178, 112)
MID_S = (222, 176, 70)
WEAK_S = (208, 82, 76)


def dark_bg() -> Image.Image:
    img = Image.new("RGBA", (N, N), (0, 0, 0, 255))
    d = ImageDraw.Draw(img)
    for y in range(N):
        f = y / (N - 1)
        c = tuple(int(round(DARK_TOP[k] + (DARK_BOTTOM[k] - DARK_TOP[k]) * f)) for k in range(3))
        d.line([(0, y), (N, y)], fill=c + (255,))
    return img


def dots(colour, spacing: float, radius: float) -> Image.Image:
    layer = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    step = spacing * N
    r = radius * N
    y = step / 2
    while y < N:
        x = step / 2
        while x < N:
            d.ellipse([x - r, y - r, x + r, y + r], fill=colour + (255,))
            x += step
        y += step
    return layer


def wedge(origin, r_in: float, r_out: float, a0: float, a1: float) -> Image.Image:
    ox, oy = origin
    outer = Image.new("L", (N, N), 0)
    ImageDraw.Draw(outer).pieslice([(ox - r_out) * N, (oy - r_out) * N,
                                    (ox + r_out) * N, (oy + r_out) * N], a0, a1, fill=255)
    if r_in <= 0:
        return outer
    inner = Image.new("L", (N, N), 0)
    ImageDraw.Draw(inner).pieslice([(ox - r_in) * N, (oy - r_in) * N,
                                    (ox + r_in) * N, (oy + r_in) * N], a0, a1, fill=255)
    return Image.composite(outer, Image.new("L", (N, N), 0),
                           Image.eval(inner, lambda v: 255 - v))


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


def build(name: str, origin, rings, a0: float, a1: float,
          spacing: float = 0.0625, dot: float = 0.0070) -> None:
    bg = dark_bg()
    bg = Image.alpha_composite(bg, dots(GRID_LIGHT, spacing, dot))

    fg = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    for r_in, r_out, colour in rings:
        fg.paste(colour + (255,), (0, 0), wedge(origin, r_in, r_out, a0, a1))

    r_max = max(r[1] for r in rings)
    over = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    over.paste(dots(GRID_DARK, spacing, dot), (0, 0), wedge(origin, 0.0, r_max, a0, a1))
    fg = Image.alpha_composite(fg, over)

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


BASE_ORIGIN = (0.175, 0.845)
BASE_RINGS = [(0.115, 0.235, STRONG), (0.275, 0.395, MID), (0.435, 0.555, WEAK)]


if __name__ == "__main__":
    build("t1-base", BASE_ORIGIN, BASE_RINGS, 270, 360)

    build("t2-air", BASE_ORIGIN,
          [(0.110, 0.200, STRONG), (0.255, 0.345, MID), (0.400, 0.490, WEAK)], 270, 360)

    build("t3-big", (0.135, 0.870),
          [(0.130, 0.280, STRONG), (0.325, 0.475, MID), (0.520, 0.670, WEAK)], 270, 360)

    build("t4-fine", BASE_ORIGIN, BASE_RINGS, 270, 360, spacing=0.0500, dot=0.0060)

    build("t5-soft", BASE_ORIGIN,
          [(0.115, 0.235, STRONG_S), (0.275, 0.395, MID_S), (0.435, 0.555, WEAK_S)], 270, 360)

    build("t6-four", BASE_ORIGIN,
          [(0.100, 0.185, STRONG), (0.225, 0.310, LIME),
           (0.350, 0.435, MID), (0.475, 0.560, WEAK)], 270, 360)

    names = ["t1-base", "t2-air", "t3-big", "t4-fine", "t5-soft", "t6-four"]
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
        canvas.save(OUT / f"sheet-v24-{label}.png")
    print("sheet ok")
