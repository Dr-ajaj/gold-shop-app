#!/usr/bin/env python3
"""Puts a new web build on the site and keeps the one before it.

  python3 tool/publish_web.py <shop_id> <build/web> <site repo checkout>

The build that was in <slug>/app/ moves to <slug>/app-prev/, so the hub's
«الرجوع للنسخة السابقة» has somewhere to send the shop. Both get
web_channel.js, a few lines that run before the app (a build that cannot even
start can still be left behind). The shop server names the build to skip, so a
newer publish brings everyone forward again. Commit and push the site
afterwards.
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


def shop_config(shop_id):
    for folder in ("saudi", "shops"):
        path = ROOT / folder / shop_id / "shop.json"
        if path.is_file():
            return json.loads(path.read_text(encoding="utf-8"))
    raise SystemExit(f"no shop.json for {shop_id}")


def version_of(folder):
    path = folder / "version.json"
    if not path.is_file():
        return None
    data = json.loads(path.read_text(encoding="utf-8"))
    return data.get("version"), data.get("build_number")


def add_channel(folder, base, config, latest):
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
        CHANNEL % (json.dumps(server), json.dumps(config["supabase_anon_key"]), latest), encoding="utf-8")


def publish(shop_id, build, site, config=None):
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
    add_channel(app, f"/{slug}/app/", config, latest)
    if prev.is_dir():
        add_channel(prev, f"/{slug}/app-prev/", config, latest)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    publish(*sys.argv[1:])
    print("copied; commit and push the site")
