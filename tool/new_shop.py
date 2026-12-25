#!/usr/bin/env python3
"""Make a new shop's app from the template: name, logo and icon.

  python3 tool/new_shop.py <id> --name "الاسم" --name-en "Name" --logo logo.png \\
      [--icon emblem.png] [--country SA] [--no 2] [--short "اسم الأيقونة"]
      [--icon-color #E8CD84]
      [--color primary=#0F6B4F --color bg=#F6F7F4 ...] [--keep-logo-colors] [--force]

Writes the shop's folder (shop.json, logos, icons): saudi/<id>/ for a Saudi
shop, next to the Saudi base (saudi/saudi_base), or shops/<id>/ for a Syrian
one. Only the logo is needed: an
image on a transparent or one-colour background. --icon is the emblem alone,
for a logo whose words are too small for an app icon. Colours not given come
from the template (the light ivory), or are worked out from the ones given.

The server address stays empty until the customer's own server exists: until
then the app says so instead of opening. A different interface for the customer
is separate: lib/shops/registry.dart.
"""
import argparse, json, os, re, sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOGO = (480, 344)
# Folder of the shops of each country. An id is used once over both.
FOLDER = {"SA": "saudi", "SY": "shops"}
IVORY = {"bg": "#F7F3ED", "card": "#FCFAF7", "line": "#D6CBBE", "text": "#2B1F1A", "label": "#6F5E54", "value": "#4A332C",
         "primary": "#C9A44A", "primary_press": "#B38F3C", "soft": "#EAE2D7", "danger": "#A23B2A", "ok": "#4D6B2A"}


def rgb(h):
    return tuple(int(h[i:i + 2], 16) for i in (1, 3, 5))


def hexa(c):
    return "#%02X%02X%02X" % tuple(max(0, min(255, round(x))) for x in c)


def mix(a, b, t):
    """[a] moved [t] of the way to [b]."""
    return hexa([x + (y - x) * t for x, y in zip(rgb(a), rgb(b))])


def lum(h):
    v = [x / 255 for x in rgb(h)]
    v = [x / 12.92 if x <= .03928 else ((x + .055) / 1.055) ** 2.4 for x in v]
    return .2126 * v[0] + .7152 * v[1] + .0722 * v[2]


def contrast(a, b):
    x, y = sorted((lum(a), lum(b)), reverse=True)
    return (x + .05) / (y + .05)


def palette(given):
    """The given colours, and what follows from them for the rest."""
    for k, v in given.items():
        if k not in IVORY and k not in ("icon_bg", "on_primary"):
            sys.exit(f"unknown colour: {k} (one of {', '.join(IVORY)}, on_primary, icon_bg)")
        if not re.fullmatch(r"#[0-9A-Fa-f]{6}", v):
            sys.exit(f"colour {k} must look like #C9A44A, not {v}")
    c = {**IVORY, **{k: v.upper() for k, v in given.items() if k in IVORY}}
    if "primary" in given and "primary_press" not in given:
        c["primary_press"] = mix(c["primary"], "#000000", .14)
    if "bg" in given or "text" in given:
        for k, a, b, t in (("card", "bg", "#FFFFFF", .6), ("soft", "bg", "text", .07), ("line", "bg", "text", .18),
                           ("label", "text", "bg", .32), ("value", "text", "bg", .12)):
            if k not in given:
                c[k] = mix(c.get(a, a), c.get(b, b), t)
    # Words on the main buttons: the text colour, or white on a dark main colour.
    c["on_primary"] = given.get("on_primary") or (c["text"] if contrast(c["text"], c["primary"]) >= contrast("#FFFFFF", c["primary"]) else "#FFFFFF")
    for a, b, least in (("on_primary", "primary", 4.5), ("text", "bg", 7), ("text", "card", 7), ("value", "card", 4.5), ("label", "card", 4.5), ("danger", "card", 4.5)):
        if contrast(c[a], c[b]) < least:
            sys.exit(f"«{a}» {c[a]} is hard to read on «{b}» {c[b]} ({contrast(c[a], c[b]):.1f}, needs {least})")
    return c


def cutout(path):
    """The drawing without its background, trimmed."""
    im = Image.open(path).convert("RGBA")
    if im.getchannel("A").getextrema()[0] > 250:  # no transparency: the corner colour is the background
        import numpy as np
        a = np.asarray(im.convert("RGB")).astype(float)
        corners = np.array([a[2, 2], a[2, -3], a[-3, 2], a[-3, -3]])
        if np.abs(corners - corners[0]).max() > 24:
            sys.exit(f"{path}: needs a transparent or one-colour background")
        d = np.sqrt(((a - corners.mean(0)) ** 2).sum(2))
        alpha = np.clip((d - 14) / 46, 0, 1) * 255
        im.putalpha(Image.fromarray(alpha.astype("uint8")))
    box = im.getchannel("A").point(lambda v: 255 if v > 24 else 0).getbbox()
    if box is None:
        sys.exit(f"{path}: the image is empty")
    return im.crop(box)


def paint(im, color):
    """The same drawing in one colour."""
    out = Image.new("RGBA", im.size, rgb(color) + (0,))
    out.putalpha(im.getchannel("A"))
    return out


def ink(im):
    """Average colour of the drawing itself."""
    small = im.resize((64, 64), Image.BOX)
    px = [p for p in small.getdata() if p[3] > 60]
    n = sum(p[3] for p in px)
    return hexa([sum(p[i] * p[3] for p in px) / n for i in range(3)])


def fit(im, w, h):
    k = min(w / im.width, h / im.height)
    return im.resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.LANCZOS)


def centred(im, size, background=None):
    c = Image.new("RGBA", size, (0, 0, 0, 0) if background is None else rgb(background) + (255,))
    c.alpha_composite(im, ((size[0] - im.width) // 2, (size[1] - im.height) // 2))
    return c


def emblem(im, size, reach, background=None):
    """[im] inside a circle [reach] of the square wide (never cut by a round icon)."""
    k = size * reach / (im.width ** 2 + im.height ** 2) ** .5
    k = min(k, size * .74 / max(im.size))
    return centred(im.resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.LANCZOS), (size, size), background)


def make(a, root=ROOT):
    if not re.fullmatch(r"[a-z][a-z0-9_]{1,30}", a.id):
        sys.exit("id: small English letters, digits and _ only, starting with a letter")
    if a.country not in FOLDER:
        sys.exit("country: SA or SY")
    rel = f"{FOLDER[a.country]}/{a.id}"
    out = os.path.join(root, rel)
    for c, f in FOLDER.items():
        if c != a.country and os.path.exists(os.path.join(root, f, a.id)):
            sys.exit(f"{f}/{a.id} is a shop of the other country ({c}): choose another id")
    if os.path.exists(out) and not a.force:
        sys.exit(f"{rel} is already there (--force makes it again)")
    given = dict(x.split("=", 1) for x in a.color)
    colors = palette(given)
    icon_bg = given.get("icon_bg", colors["bg"]).upper()
    logo = cutout(a.logo)
    mark = cutout(a.icon) if a.icon else logo
    if a.icon_color:
        if not re.fullmatch(r"#[0-9A-Fa-f]{6}", a.icon_color):
            sys.exit("--icon-color must look like #C9A44A")
        mark = paint(mark, a.icon_color)
    if contrast(ink(mark), icon_bg) < 1.8:
        sys.exit(f"the icon {ink(mark)} hardly shows on its background {icon_bg}: give --icon-color or --color icon_bg")
    # A made-again shop keeps what was filled in by hand (the server, …).
    try:
        old = json.load(open(os.path.join(out, "shop.json"), encoding="utf-8"))
    except FileNotFoundError:
        old = {}
    flat = a.id.replace("_", "")
    cfg = {
        **old,
        "shop_id": a.id,
        "country": a.country,
        "name_ar": a.name,
        "name_en": a.name_en,
        "display_name": a.short or a.name,
        "customer_no": a.no,
        "owner": a.owner if a.owner is not None else old.get("owner", ""),
        "tagline_ar": a.tagline,
        "logo": "logo.png",
        "logo_mask": "logo_mask.png",
        "logo_gold": not a.keep_logo_colors,
        "logo_star": False,
        "colors": colors,
        "icon_bg": icon_bg,
        "supabase_url": old.get("supabase_url", ""),
        "supabase_anon_key": old.get("supabase_anon_key", ""),
        "google_enabled": old.get("google_enabled", False),
        "app_id": old.get("app_id", f"app.goldshop.{flat}"),
        "exe_name": old.get("exe_name", re.sub(r"[^A-Za-z0-9]", "", a.name_en) or flat),
    }
    os.makedirs(os.path.join(out, "web"), exist_ok=True)

    def save(im, name):
        im.save(os.path.join(out, name), optimize=True)

    with open(os.path.join(out, "shop.json"), "w", encoding="utf-8") as f:
        json.dump(cfg, f, ensure_ascii=False, indent=2)
        f.write("\n")
    with open(os.path.join(out, "release.json"), "w", encoding="utf-8") as f:
        f.write('{\n  "required": false\n}\n')
    small = centred(fit(logo, LOGO[0] - 24, LOGO[1] - 24), LOGO)
    save(small, "logo.png")
    white = Image.new("RGBA", LOGO, (255, 255, 255, 0))
    white.putalpha(small.getchannel("A"))
    save(white, "logo_mask.png")
    full = emblem(mark, 1024, .82, icon_bg)
    save(full.convert("RGB"), "app_icon.png")
    # Android cuts its icon to a circle 66/108 of the layer wide.
    save(emblem(mark, 1024, .58), "app_icon_foreground.png")
    # The web's «maskable» icons may be cut to a circle 80 % wide.
    mask = emblem(mark, 1024, .70, icon_bg)
    for name, src, size in (("Icon-192", full, 192), ("Icon-512", full, 512), ("Icon-maskable-192", mask, 192),
                            ("Icon-maskable-512", mask, 512), ("apple-touch-icon", full, 180), ("favicon", full, 32)):
        save(src.convert("RGB").resize((size, size), Image.LANCZOS), f"web/{name}.png")

    az = os.path.join(root, "azure-pipelines.yml")
    if os.path.exists(az):
        s = open(az, encoding="utf-8").read()
        m = re.search(r"values: \[([a-z0-9_, ]+)\]", s)
        if m and a.id not in re.split(r",\s*", m[1]):
            open(az, "w", encoding="utf-8").write(s.replace(m[0], f"values: [{m[1]}, {a.id}]"))
    print(f"{rel} ready. Build it with SHOP={a.id} after: dart tool/shop_identity.dart {a.id}")
    if not cfg["supabase_url"]:
        print("supabase_url / supabase_anon_key are empty: fill them when the customer's server exists")
    return out


def parser():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("id")
    p.add_argument("--name", required=True)
    p.add_argument("--name-en", required=True)
    p.add_argument("--short", help="name under the icon (default: --name)")
    p.add_argument("--logo", required=True)
    p.add_argument("--icon")
    p.add_argument("--icon-color", metavar="#HEX", help="draw the icon in this one colour")
    p.add_argument("--country", default="SA")
    p.add_argument("--no", type=int, default=0, help="customer number")
    p.add_argument("--owner")
    p.add_argument("--tagline", default="حسابات المبيعات والمشتريات")
    p.add_argument("--color", action="append", default=[], metavar="NAME=#HEX")
    p.add_argument("--keep-logo-colors", action="store_true", help="show the logo as it is, not in gold")
    p.add_argument("--force", action="store_true")
    return p


if __name__ == "__main__":
    make(parser().parse_args())
