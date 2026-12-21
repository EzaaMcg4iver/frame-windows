"""Generate logo/icon Frame — logo no.6 Stacked Frames.

Sumber: ~/workspace/frame-logo-preview/index.html varian 06.
SVG viewBox 64x64:
  <rect x=8  y=8  width=36 height=36 rx=8 stroke-width=5 opacity=.35-.4/>  (belakang, outline)
  <rect x=20 y=20 width=36 height=36 rx=8 fill=currentColor/>              (depan, solid)
Mono Material: hitam #111114, putih #F4F4F6.
Output: assets/frame.png (tile hitam 512), assets/frame-logo-white.png,
assets/frame-logo-black.png (transparan 256), assets/frame.ico ->
windows/runner/resources/app_icon.ico.
"""
from PIL import Image, ImageDraw
import pathlib
import shutil

ROOT = pathlib.Path(__file__).resolve().parent.parent
A = ROOT / "assets"
A.mkdir(parents=True, exist_ok=True)
(ROOT / "windows/runner/resources").mkdir(parents=True, exist_ok=True)

BLACK = (17, 17, 20, 255)      # #111114
WHITE = (244, 244, 246, 255)   # #F4F4F6


def logo(size, fg, bg=None, inset=0.0):
    S = size * 4  # supersample 4x biar tepi mulus
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    if bg:
        d.rounded_rectangle([0, 0, S - 1, S - 1], radius=int(S * 0.22), fill=bg)

    # map viewBox 0..64 ke kotak inset..1-inset
    def X(v):
        return (inset + (1 - 2 * inset) * v / 64) * S

    def rect(x, y, w, h, r):
        return [X(x), X(y), X(x + w), X(y + h)], (1 - 2 * inset) * r / 64 * S

    stroke = max(2, round(5 / 64 * (1 - 2 * inset) * S))

    # Frame belakang: outline semi-transparan (opacity .4).
    # Layer terpisah + alpha_composite biar alpha-nya nge-blend ke bg/tile,
    # ora nimpa mentah.
    overlay = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    od = ImageDraw.Draw(overlay)
    box, radius = rect(8, 8, 36, 36, 8)
    od.rounded_rectangle(box, radius=radius,
                         outline=fg[:3] + (round(255 * 0.4),), width=stroke)
    im = Image.alpha_composite(im, overlay)

    # Frame depan: solid, nutupin sudut frame belakang.
    d = ImageDraw.Draw(im)
    box, radius = rect(20, 20, 36, 36, 8)
    d.rounded_rectangle(box, radius=radius, fill=fg)

    return im.resize((size, size), Image.LANCZOS)


logo(512, WHITE, BLACK, 0.13).save(A / "frame.png")
logo(256, WHITE, None, 0.02).save(A / "frame-logo-white.png")
logo(256, BLACK, None, 0.02).save(A / "frame-logo-black.png")
sizes = [16, 24, 32, 48, 64, 128, 256]
imgs = [logo(s, WHITE, BLACK, 0.13) for s in sizes]
imgs[-1].save(A / "frame.ico", sizes=[(s, s) for s in sizes])
print("logo ok")
shutil.copy(A / "frame.ico", ROOT / "windows/runner/resources/app_icon.ico")
print("assets ok")
