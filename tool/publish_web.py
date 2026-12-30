#!/usr/bin/env python3
"""Puts a new web build on the site and keeps the one before it.

  python3 tool/publish_web.py <shop_id> <build/web> <site repo checkout>

The build that was in <slug>/app/ moves to <slug>/app-prev/, so the hub's
«الرجوع للنسخة السابقة» has somewhere to send the shop. Both get
web_channel.js, a few lines that run before the app (a build that cannot even
start can still be left behind). The shop server names the build to skip, so a
newer publish brings everyone forward again. Commit and push the site
afterwards.

A Saudi-base shop also gets <slug>/screen/: its «شاشة الأسعار» for a TV,
Dar Dahab's own HTML screen (saudi/saudi_base/screen/index.html with the
shop's name, colours, logo and server filled in). web_channel.js sends the
app's TV link (app/#/prices/<token>) there before the app even loads.
"""
import json
import pathlib
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

CHANNEL = """// Written by tool/publish_web.py. Which of the two builds to open: the hub can
// name the published build as one to skip (web_channel), and this shop then
// opens the one kept before it.
(function () {
  var server = %s, key = %s, latest = %d, slot = 'webSkip:' + server;
  var here = location.pathname.indexOf('/app-prev/') >= 0;
  function go(previous) {
    if (previous === here) return;
    var to = previous ? location.pathname.replace('/app/', '/app-prev/')
                      : location.pathname.replace('/app-prev/', '/app/');
    if (to !== location.pathname) location.replace(to + location.search + location.hash);
  }
  try { if (localStorage.getItem(slot) === String(latest)) go(true); } catch (e) {}
  fetch(server + '/rest/v1/rpc/web_channel', {
    method: 'POST', cache: 'no-store', body: '{}',
    headers: {apikey: key, 'Content-Type': 'application/json'}
  }).then(function (r) { return r.ok ? r.json() : null; }).then(function (j) {
    if (!j) return;
    try { localStorage.setItem(slot, String(j.skip)); } catch (e) {}
    go(j.skip === latest);
  }).catch(function () {});
})();
"""


# Sends the app's TV link of the prices to the HTML screen (Saudi base).
TO_SCREEN = """// The prices' TV link opens the shop's HTML screen (../screen/).
(function () {
  var m = location.hash.match(/^#\\/?prices\\/([0-9A-Za-z]{6,16})\\/?$/);
  if (m) location.replace(location.pathname.replace(/\\/app(-prev)?\\/.*$/, '/screen/') + '#/prices/' + m[1]);
})();
"""

SCREEN = ROOT / "saudi" / "saudi_base" / "screen" / "index.html"


def shop_dir(shop_id):
    for folder in ("saudi", "shops"):
        path = ROOT / folder / shop_id
        if (path / "shop.json").is_file():
            return path
    raise SystemExit(f"no shop.json for {shop_id}")


def shop_config(shop_id):
    return json.loads((shop_dir(shop_id) / "shop.json").read_text(encoding="utf-8"))


def write_screen(shop_id, config, out, source=None):
    """The shop's HTML price screen in [out] (name, colours, logo, server)."""
    source = pathlib.Path(source) if source else shop_dir(shop_id)
    colors = config.get("colors") or {}
    fill = {
        "__NAME__": config.get("display_name") or config.get("name_ar") or "",
        "__SB_URL__": config["supabase_url"].rstrip("/"),
        "__SB_KEY__": config["supabase_anon_key"],
    }
    for key, fallback in (("bg", "#F7F3ED"), ("card", "#FCFAF7"), ("value", "#2B1F1A"), ("primary", "#B38F3C"),
                          ("label", "#6F5E54"), ("line", "#D6CBBE"), ("soft", "#EAE2D7"), ("text", "#4A332C")):
        fill[f"__{key.upper()}__"] = colors.get(key, fallback)
    html = SCREEN.read_text(encoding="utf-8")
    for k, v in fill.items():
        html = html.replace(k, v.replace("<", "").replace("'", "").replace('"', ""))
    out = pathlib.Path(out)
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    (out / "index.html").write_text(html, encoding="utf-8")
    for name in ("logo.png", "logo_mask.png"):
        if (source / name).is_file():
            shutil.copyfile(source / name, out / name)


def version_of(folder):
    path = folder / "version.json"
    if not path.is_file():
        return None
    data = json.loads(path.read_text(encoding="utf-8"))
    return data.get("version"), data.get("build_number")


def add_channel(folder, base, config, latest, screen=False):
    """Points <base href> at [base] and loads web_channel.js right after it."""
    page = folder / "index.html"
    html = page.read_text(encoding="utf-8")
    start = html.index("<base href=")
    end = html.index(">", start) + 1
    tag = '<script src="web_channel.js"></script>'
    rest = html[end:].replace("\n  " + tag, "", 1)
    page.write_text(f'{html[:start]}<base href="{base}">\n  {tag}{rest}', encoding="utf-8")
    server = config["supabase_url"].rstrip("/")
    (folder / "web_channel.js").write_text(
        (TO_SCREEN if screen else "") + CHANNEL % (json.dumps(server), json.dumps(config["supabase_anon_key"]), latest),
        encoding="utf-8")


def publish(shop_id, build, site, config=None, source=None):
    config = config or shop_config(shop_id)
    build, slug = pathlib.Path(build), shop_id.replace("_", "").lower()
    if not (build / "index.html").is_file():
        raise SystemExit(f"{build} is not a web build")
    app, prev = pathlib.Path(site) / slug / "app", pathlib.Path(site) / slug / "app-prev"
    # Publishing the same version again must not lose the one to go back to.
    if app.is_dir() and version_of(app) != version_of(build):
        shutil.rmtree(prev, ignore_errors=True)
        app.rename(prev)
    shutil.rmtree(app, ignore_errors=True)
    shutil.copytree(build, app)
    latest = int(version_of(app)[1])
    screen = config.get("base") == "saudi" or shop_id == "saudi_base"
    if screen:
        write_screen(shop_id, config, pathlib.Path(site) / slug / "screen", source)
    add_channel(app, f"/{slug}/app/", config, latest, screen)
    if prev.is_dir():
        add_channel(prev, f"/{slug}/app-prev/", config, latest, screen)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    publish(*sys.argv[1:])
    print("copied; commit and push the site")
