#!/usr/bin/env python3
"""Emblem-only app icon for a shop: crops the mark (no text) from the shop's
full logo icon (shops/<shop>/icon.png), redraws it as one flat colour with smooth edges, large, on the
shop background. Writes:
  shops/<shop>/app_icon.png            1024 square, emblem on bg (iOS, Windows, legacy Android)
  shops/<shop>/app_icon_foreground.png 1024 transparent, emblem inside the
                                       adaptive-icon safe zone (Android 8+)
  windows/runner/resources/app_icon.ico  multi-size Windows icon (16 … 256)
                                       from app_icon.png
Usage: python3 tool/make_app_icon.py dar_dahab [--preview out.png]
       python3 tool/make_app_icon.py dar_dahab --ico-only   (Pillow only; CI
       runs this after `dart run flutter_launcher_icons`, which writes a
       single 256 px .ico)
A Saudi shop's folder is saudi/<shop> instead of shops/<shop>.
"""
import json, os, sys
from PIL import Image, ImageFilter

shop = sys.argv[1] if len(sys.argv) > 1 and not sys.argv[1].startswith("--") else "dar_dahab"
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sdir = next((d for d in (os.path.join(root, p, shop) for p in ("shops", "saudi")) if os.path.isdir(d)), os.path.join(root, "shops", shop))
ICO_SIZES = (16, 24, 32, 48, 64, 128, 256)
ICO_PATH = os.path.join(root, "windows", "runner", "resources", "app_icon.ico")


def write_ico(png_path=os.path.join(sdir, "app_icon.png"), ico_path=ICO_PATH):
    """Every size drawn from the 1024 source (LANCZOS); the small ones get a
    light sharpen so the emblem stays crisp in the taskbar / title bar."""
    src = Image.open(png_path).convert("RGBA")
    frames = []
    for s in ICO_SIZES:
        f = src.resize((s, s), Image.LANCZOS)
        if s <= 48:
            f = f.filter(ImageFilter.UnsharpMask(radius=0.6, percent=60, threshold=1))
        frames.append(f)
    frames[-1].save(ico_path, format="ICO", sizes=[(s, s) for s in ICO_SIZES], append_images=frames[:-1])
    with Image.open(ico_path) as chk:
        got = sorted(chk.info.get("sizes", []))
    assert got == [(s, s) for s in ICO_SIZES], got
    print("ico", ico_path, [s for s, _ in got])


if "--ico-only" in sys.argv:
    write_ico()
    sys.exit(0)

import numpy as np  # noqa: E402  (not needed for --ico-only)
cfg = json.load(open(os.path.join(sdir, "shop.json"), encoding="utf-8"))
bg_hex = cfg["colors"]["bg"].lstrip("#")
BG = np.array([int(bg_hex[i:i + 2], 16) for i in (0, 2, 4)], float)

src = np.array(Image.open(os.path.join(sdir, "icon.png")).convert("RGB")).astype(float)
src_bg = src[8, 8]
# The emblem is the top block of the logo (above the Arabic name).
diff = np.abs(src - src_bg).sum(2)
rows = np.where(diff.max(1) > 30)[0]
gap = np.where(np.diff(rows) > 20)[0]
top_end = rows[gap[0]] + 1 if len(gap) else rows[-1] + 1
block = diff[: top_end]
ys, xs = np.where(block > 30)
y0, y1, x0, x1 = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
pad = 6
crop = src[y0 - pad: y1 + pad, x0 - pad: x1 + pad]
ink = np.median(crop[np.abs(crop - src_bg).sum(2) > 200], 0)
# alpha = position between background and ink colour
v = ink - src_bg
alpha = np.clip(((crop - src_bg) @ v) / (v @ v), 0, 1)


def emblem(width):
    """Emblem alpha at [width] px wide (supersampled, edges tightened)."""
    h = round(alpha.shape[0] * width / alpha.shape[1])
    a = Image.fromarray((alpha * 255).astype(np.uint8)).resize((width * 4, h * 4), Image.LANCZOS)
    a = np.asarray(a).astype(float) / 255
    a = np.clip((a - 0.5) * 1.6 + 0.5, 0, 1)  # crisper edge after upscaling
    a = Image.fromarray((a * 255).astype(np.uint8)).resize((width, h), Image.LANCZOS)
    return a


def compose(size, width, background):
    a = emblem(width)
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0) if background is None else tuple(int(x) for x in background) + (255,))
    layer = Image.new("RGBA", a.size, tuple(int(x) for x in ink) + (255,))
    layer.putalpha(a)
    # optical centre: a touch above the geometric centre (the star sits on top)
    pos = ((size - a.size[0]) // 2, (size - a.size[1]) // 2 + round(size * 0.01))
    canvas.alpha_composite(layer, pos)
    return canvas


full = compose(1024, 700, BG).convert("RGB")
full.save(os.path.join(sdir, "app_icon.png"), optimize=True)
fg = compose(1024, 500, None)  # diagonal < 61% of the layer: the 66dp safe circle of 108dp adaptive icons
fg.save(os.path.join(sdir, "app_icon_foreground.png"), optimize=True)
write_ico()
print("ink", ink.round(), "emblem crop", (x1 - x0, y1 - y0))

if "--preview" in sys.argv:
    out = sys.argv[sys.argv.index("--preview") + 1]
    W = 1500
    sheet = Image.new("RGB", (W, 620), (40, 32, 28))
    big = full.resize((512, 512), Image.LANCZOS)
    m = Image.new("L", (512, 512), 0)
    from PIL import ImageDraw
    ImageDraw.Draw(m).rounded_rectangle((0, 0, 511, 511), radius=115, fill=255)
    sheet.paste(big, (40, 54), m)
    # Android adaptive (circle mask) and small sizes
    ad = Image.new("RGBA", (1024, 1024), tuple(int(x) for x in BG) + (255,))
    ad.alpha_composite(fg)
    v = round(1024 * 72 / 108)  # visible 72dp viewport of the 108dp layer
    ad = ad.crop(((1024 - v) // 2, (1024 - v) // 2, (1024 + v) // 2, (1024 + v) // 2)).resize((300, 300), Image.LANCZOS)
    cm = Image.new("L", (300, 300), 0)
    ImageDraw.Draw(cm).ellipse((0, 0, 299, 299), fill=255)
    sheet.paste(ad.convert("RGB"), (600, 54), cm)
    x = 960
    for s in (180, 120, 60):
        sm = full.resize((s, s), Image.LANCZOS)
        mm = Image.new("L", (s, s), 0)
        ImageDraw.Draw(mm).rounded_rectangle((0, 0, s - 1, s - 1), radius=round(s * .225), fill=255)
        sheet.paste(sm, (x, 54), mm)
        x += s + 30
    sheet.save(out)
    print("preview", out)
