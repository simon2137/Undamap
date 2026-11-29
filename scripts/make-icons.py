"""Generate the HarmonyOS launcher icons from the upstream app-icon.svg.

Upstream (reference/upstream/desktop/app-icon.svg) draws the BrandMark
(a survey point under two signal arcs) in white on a #232837 -> #13151b
vertical gradient, inside macOS's 824px icon grid.

HarmonyOS composes a layered icon from a background and a foreground and then
applies its own shape mask, so here the gradient is full-bleed and the glyph
sits inside the foreground safe zone.

    python scripts/make-icons.py

writes background.png / foreground.png (1024) and startIcon.png (144) into
both AppScope/resources/base/media and entry/src/main/resources/base/media.
"""
import os
import subprocess

from PIL import Image

EDGE = r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'
TMP = os.path.join('.cache', 'iconbuild')

TARGETS = [
    os.path.join('AppScope', 'resources', 'base', 'media'),
    os.path.join('entry', 'src', 'main', 'resources', 'base', 'media'),
]

# The gradient of app-icon.svg: <linearGradient id="bg" x1=0 y1=0 x2=0 y2=1>
TOP = (0x23, 0x28, 0x37)
BOTTOM = (0x13, 0x15, 0x1b)

# BrandMark.tsx, on its 24x24 grid.
BRAND_ARCS = (
    'M4.5 12.5a9 9 0 0 1 15 0',
    'M8 16a4.5 4.5 0 0 1 8 0',
)
BRAND_DOT = (12, 19.5, 2)  # cx, cy, r
DOT_COLOR = '#6d54cf'


def render_svg(svg, out_png, size):
    """Render an SVG string to a transparent PNG at `size` px with Edge."""
    os.makedirs(TMP, exist_ok=True)
    tag = os.path.basename(out_png).replace('.png', '')
    html = os.path.join(TMP, tag + '.html')
    with open(html, 'w', encoding='utf-8') as f:
        f.write('<!doctype html><html><head><meta charset="utf-8"><style>'
                'html,body{margin:0;padding:0;background:transparent}'
                'svg{display:block}</style></head><body>' + svg + '</body></html>')
    subprocess.run([EDGE, '--headless=new', '--disable-gpu', '--hide-scrollbars',
                    '--default-background-color=00000000',
                    '--screenshot=' + os.path.abspath(out_png),
                    '--window-size=%d,%d' % (size, size),
                    '--force-device-scale-factor=1',
                    'file:///' + os.path.abspath(html).replace('\\', '/')],
                   capture_output=True)
    if not os.path.exists(out_png):
        raise RuntimeError('Edge did not write ' + out_png)
    return Image.open(out_png).convert('RGBA')


def gradient(size=1024):
    """The vertical gradient of app-icon.svg, full-bleed."""
    im = Image.new('RGB', (1, size))
    px = im.load()
    for y in range(size):
        t = y / (size - 1)
        px[0, y] = tuple(round(TOP[i] + (BOTTOM[i] - TOP[i]) * t) for i in range(3))
    return im.resize((size, size), Image.BILINEAR).convert('RGBA')


def glyph_svg(box, stroke, color, dot_color=DOT_COLOR, with_dot=True):
    """The BrandMark drawn to fill `box` (the glyph's own bounds, in 24-grid units)."""
    x0, y0, x1, y1 = box
    parts = []
    for d in BRAND_ARCS:
        parts.append('<path d="%s" fill="none" stroke="%s" stroke-width="%s" '
                     'stroke-linecap="round"/>' % (d, color, stroke))
    if with_dot:
        cx, cy, r = BRAND_DOT
        parts.append('<circle cx="%s" cy="%s" r="%s" fill="%s"/>' % (cx, cy, r, dot_color))
    return ''.join(parts)


def foreground(size=1024, glyph_px=560):
    """Transparent foreground: the mark centred, sized for the safe zone."""
    # glyph bounds on the 24 grid, including the stroke
    gx0, gx1 = 4.5 - 0.9, 19.5 + 0.9
    gy0, gy1 = 8.4 - 0.9, 21.5 + 0.9
    gw, gh = gx1 - gx0, gy1 - gy0
    scale = glyph_px / max(gw, gh)
    w, h = gw * scale, gh * scale
    ox, oy = (size - w) / 2 - gx0 * scale, (size - h) / 2 - gy0 * scale
    svg = ('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" '
           'viewBox="0 0 %d %d"><g transform="translate(%.2f %.2f) scale(%.4f)">%s</g></svg>'
           % (size, size, size, size, ox, oy, scale,
              glyph_svg((gx0, gy0, gx1, gy1), 1.8, '#ffffff')))
    return render_svg(svg, os.path.join(TMP, 'foreground.png'), size)


def rounded_full_icon(size=1024):
    """The whole icon as one square: gradient plate + mark (for the splash)."""
    plate = gradient(size)
    fg = foreground(size, glyph_px=int(size * 0.55))
    plate.alpha_composite(fg)
    return plate


def main():
    os.makedirs(TMP, exist_ok=True)
    bg = gradient(1024)
    fg = foreground(1024, glyph_px=560)
    start = rounded_full_icon(144)

    for target in TARGETS:
        os.makedirs(target, exist_ok=True)
        bg.save(os.path.join(target, 'background.png'))
        fg.save(os.path.join(target, 'foreground.png'))
        if target.startswith('entry'):
            start.save(os.path.join(target, 'startIcon.png'))
        print('wrote', target)

    # a preview of how the launcher icon will look once masked
    preview = bg.copy()
    preview.alpha_composite(fg)
    preview.save(os.path.join('.cache', 'icon-preview.png'))
    print('preview .cache/icon-preview.png')


if __name__ == '__main__':
    main()
