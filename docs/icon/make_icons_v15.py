"""Undamap icon — back to the house, craft only (v15).

Why v14's arch failed: a single 42 px outline occupied two thirds of the tile
with almost no information, and the bars sat in the bottom eighth. Optical
centre of mass was near the bottom edge.

Fix, three changes only:
  * bars are signal bars, not pills: flat bottom, rounded top (the OS meter)
  * four bars instead of three, heights 1 : 1.6 : 2.2 : 2.8
  * the house is 1 : 1.15 (taller than wide), apex to base, and the tallest bar
    stops below the eave line so the roof stays empty and the mass sits centred

  v15-1 house-line   light house, accent bars
  v15-2 house-solid  accent house, bars knocked out in the tile colour
  v15-3 house-weight solid roof + thin walls, accent bars
"""
import math
from pathlib import Path

from PIL import Image, ImageDraw

OUT = Path("docs/icon")
OUT.mkdir(parents=True, exist_ok=True)

S = 4
N = 1024

DARK = (18, 21, 26)
ACCENT = (63, 220, 196)
LIGHT = (233, 237, 242)

APEX = (0.500, 0.185)
EAVE_L = (0.160, 0.470)
EAVE_R = (0.840, 0.470)
WALL_L = 0.196
WALL_R = 0.804
BASE = 0.840
STROKE = 0.029

BAR_W = 0.068
BAR_GAP = 0.036
BAR_HEIGHTS = (0.085, 0.135, 0.185, 0.235)   # 1 : 1.6 : 2.2 : 2.8


def tile(colour=DARK) -> Image.Image:
    size = N * S
    im = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    ImageDraw.Draw(im).rounded_rectangle([0, 0, size - 1, size - 1],
                                         radius=int(0.225 * size), fill=colour)
    return im


def densify(points, step=1.0):
    out = []
    for (x0, y0), (x1, y1) in zip(points[:-1], points[1:]):
        n = max(1, int(math.hypot(x1 - x0, y1 - y0) / step))
        for i in range(n):
            t = i / n
            out.append((x0 + (x1 - x0) * t, y0 + (y1 - y0) * t))
    out.append(points[-1])
    return out


def stroke(base, points, width, colour):
    size = base.size[0]
    pts = densify(points, max(1.0, width / 6.0))
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    r = width / 2.0
    for x, y in pts:
        d.ellipse([x - r, y - r, x + r, y + r], fill=colour + (255,))
    return Image.alpha_composite(base, layer)


def signal_bar(d: ImageDraw.ImageDraw, x0, y0, x1, y1, colour):
    """A signal bar: rounded top, square bottom, sitting on the floor."""
    r = (x1 - x0) / 2.0
    d.rounded_rectangle([x0, y0, x1, y0 + 2 * r], radius=r, fill=colour + (255,))
    d.rectangle([x0, y0 + r, x1, y1], fill=colour + (255,))


def bar_boxes(size):
    total = len(BAR_HEIGHTS) * BAR_W + (len(BAR_HEIGHTS) - 1) * BAR_GAP
    x = (0.5 - total / 2) * size
    out = []
    for h in BAR_HEIGHTS:
        y1 = BASE * size
        out.append((x, y1 - h * size, x + BAR_W * size, y1))
        x += (BAR_W + BAR_GAP) * size
    return out


def draw_bars(base, colour):
    d = ImageDraw.Draw(base)
    for x0, y0, x1, y1 in bar_boxes(base.size[0]):
        signal_bar(d, x0, y0, x1, y1, colour)
    return base


def house_path(size):
    return [(EAVE_L[0] * size, EAVE_L[1] * size),
            (APEX[0] * size, APEX[1] * size),
            (EAVE_R[0] * size, EAVE_R[1] * size),
            (WALL_R * size, EAVE_R[1] * size),
            (WALL_R * size, BASE * size),
            (WALL_L * size, BASE * size),
            (WALL_L * size, EAVE_R[1] * size)]


def save(im: Image.Image, name: str) -> None:
    big = im.resize((N, N), Image.LANCZOS)
    big.save(OUT / f"{name}.png")
    big.resize((216, 216), Image.LANCZOS).save(OUT / f"{name}-216.png")
    print("wrote", name)


def v1_line() -> Image.Image:
    base = tile()
    base = stroke(base, house_path(N * S), int(STROKE * N * S), LIGHT)
    return draw_bars(base, ACCENT)


def v2_solid() -> Image.Image:
    size = N * S
    base = tile()
    d = ImageDraw.Draw(base)
    d.polygon([(EAVE_L[0] * size, EAVE_L[1] * size),
               (APEX[0] * size, APEX[1] * size),
               (EAVE_R[0] * size, EAVE_R[1] * size),
               (WALL_R * size, EAVE_R[1] * size),
               (WALL_R * size, BASE * size),
               (WALL_L * size, BASE * size),
               (WALL_L * size, EAVE_R[1] * size)], fill=ACCENT + (255,))
    return draw_bars(base, DARK)


def v3_weight() -> Image.Image:
    size = N * S
    base = tile()
    d = ImageDraw.Draw(base)
    d.polygon([(EAVE_L[0] * size, EAVE_L[1] * size),
               (APEX[0] * size, APEX[1] * size),
               (EAVE_R[0] * size, EAVE_R[1] * size)], fill=LIGHT + (255,))
    walls = [(WALL_L * size, EAVE_L[1] * size), (WALL_L * size, BASE * size),
             (WALL_R * size, BASE * size), (WALL_R * size, EAVE_R[1] * size)]
    base = stroke(base, walls, int(0.027 * size), LIGHT)
    return draw_bars(base, ACCENT)


def sheet(images, name: str) -> None:
    big, small = 244, 56
    pad = 26
    cols = len(images)
    for label, bg in (("light", (246, 247, 248)), ("dark", (10, 11, 14))):
        width = pad + cols * (big + pad)
        height = pad + (big + pad) + small + pad
        canvas = Image.new("RGB", (width, height), bg)
        for i, im in enumerate(images):
            thumb = im.resize((big, big), Image.LANCZOS)
            canvas.paste(thumb, (pad + i * (big + pad), pad), thumb)
        y = pad + big + pad
        for i, im in enumerate(images):
            thumb = im.resize((small, small), Image.LANCZOS)
            canvas.paste(thumb, (pad + i * (small + 16), y), thumb)
        canvas.save(OUT / f"sheet-{name}-{label}.png")
    print("wrote sheet-" + name)


if __name__ == "__main__":
    designs = [("v15-1-house-line", v1_line()), ("v15-2-house-solid", v2_solid()),
               ("v15-3-house-weight", v3_weight())]
    for name, im in designs:
        save(im, name)
    sheet([im for _, im in designs], "v15")
