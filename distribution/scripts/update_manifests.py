#!/usr/bin/env python3
"""Update distribution/<shop>/{sidestore-source,latest}.json after a release."""
import hashlib
import argparse, datetime, json, os, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from release_policy import next_min_build, release_required  # noqa: E402

ap = argparse.ArgumentParser()
ap.add_argument("--shop", required=True)
ap.add_argument("--version", required=True)
ap.add_argument("--build", default=None)  # pubspec +N; read from pubspec.yaml when omitted
ap.add_argument("--tag", required=True)
ap.add_argument("--repo", required=True)  # owner/name
ap.add_argument("--assets", required=True)  # dir with built files
ap.add_argument("--site", default=None)  # e.g. https://dr-ajaj.github.io (binaries served from <slug>/dl/)
# REQUIRED (إجباري) / OPTIONAL (عادي) release: true|false, or auto = shops/<shop>/release.json (default required)
ap.add_argument("--required", default="auto")
# the web (PWA) build was published in this run too
ap.add_argument("--web", action="store_true")
a = ap.parse_args()

root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ddir = os.path.join(root, "distribution", a.shop)
owner, name = a.repo.split("/")
host = f"{owner.lower()}.github.io"
slug = a.shop.replace("_", "").lower()  # public path (pages.yml publishes distribution/<shop> as <slug>)
if a.site:
    pages = f"{a.site.rstrip('/')}/{slug}"
    rel = f"{pages}/dl"
else:
    pages = f"https://{host}/{slug}" if name.lower() == host else f"https://{host}/{name}/{slug}"
    rel = f"https://github.com/{a.repo}/releases/download/{a.tag}"
now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def load(p, default):
    try:
        with open(p, encoding="utf-8") as f:
            return json.load(f)
    except FileNotFoundError:
        return default


def save(p, d):
    with open(p, "w", encoding="utf-8") as f:
        json.dump(d, f, ensure_ascii=False, indent=2)
        f.write("\n")


def find(suffix):
    for fn in sorted(os.listdir(a.assets)):
        if fn.startswith(a.shop) and fn.endswith(suffix):
            return fn
    return None


def entry(fn):
    if not fn:
        return None
    path = os.path.join(a.assets, fn)
    with open(path, "rb") as f:
        digest = hashlib.file_digest(f, "sha256").hexdigest()
    return {"file": fn, "url": f"{rel}/{fn}", "size": os.path.getsize(path), "sha256": digest}


def read(fn, default):
    try:
        return open(os.path.join(a.assets, fn)).read().strip() or default
    except OSError:
        return default


def pubspec_build():
    """`+N` of pubspec's `version:` (the iOS CFBundleVersion), or None."""
    try:
        for line in open(os.path.join(root, "pubspec.yaml"), encoding="utf-8"):
            if line.startswith("version:") and "+" in line:
                return line.split("+", 1)[1].strip()
    except OSError:
        pass
    return None


# Visible versions were reset to 1.0.0 at build 12. The in-app update check
# of builds >= 12 compares `build`; apps up to 1.2.7 compare the dotted
# `platforms.<p>.version`, so that field gets a value they see as newer
# (they then install the real release, whose name is `display_version`).
RESET_BUILD = 12
LEGACY_LAST = (1, 2, 7)


def vtuple(v):
    return tuple(int(x) if x.isdigit() else 0 for x in (v.split("+")[0].split("-")[0].split(".") + ["0", "0"])[:3])


build_no = int(a.build or pubspec_build() or 0)
legacy_version = a.version if vtuple(a.version) > LEGACY_LAST else "1.2.8"

# never move a platform backwards (an older run finishing late). Compared per
# platform: Android/Windows and iOS are published by separate workflows.
_prev0 = load(os.path.join(ddir, "latest.json"), {})
_plat0 = _prev0.get("platforms") or {}
_have = [p for p, suf in (("android", ".apk"), ("ios", ".ipa"), ("windows", "-setup.exe"), ("windows", "-windows.zip")) if find(suf)]
if build_no and _have and all(int((_plat0.get(p) or {}).get("build") or 0) > build_no for p in _have):
    print(f"Published builds are newer than {build_no} for {sorted(set(_have))} - leaving manifests unchanged")
    sys.exit(0)

required = release_required(a.shop, a.required, root)
# previous latest.json: optional releases keep its min_build
_prev = load(os.path.join(ddir, "latest.json"), {})

shop_json = load(os.path.join(root, "shops", a.shop, "shop.json"), None) or load(os.path.join(root, "saudi", a.shop, "shop.json"), {})
name_ar = shop_json.get("name_ar", a.shop)
name_en = shop_json.get("name_en", a.shop)

apk = entry(find(".apk"))
ipa = entry(find(".ipa"))
exe = entry(find("-setup.exe"))
zp = entry(find("-windows.zip"))

# latest.json (consumed by the in-app update check and the download page).
# `build` = newest build (soft update dot for anything older); `min_build` =
# oldest build still allowed (forced «تحديث مطلوب» gate + write lock below it,
# and pg_cron copies it to the server's app_config.min_build).
latest = {
    "shop": a.shop,
    "name_ar": name_ar,
    "name_en": name_en,
    "version": a.version,
    "build": build_no,
    "min_build": next_min_build(_prev, build_no, required),
    "required": required,
    "date": now,
    "release_page": f"{pages}/" if a.site else f"https://github.com/{a.repo}/releases/tag/{a.tag}",
    "page_url": f"{pages}/",
    "sidestore_source": f"{pages}/sidestore-source.json",
    "platforms": {
        "android": {"version": legacy_version, "display_version": a.version, "build": build_no, "min_build": next_min_build(_prev, build_no, required, "android"), "url": apk and apk["url"], "size": apk and apk["size"], "sha256": apk and apk["sha256"]},
        "ios": {"version": legacy_version, "display_version": a.version, "build": build_no, "min_build": next_min_build(_prev, build_no, required, "ios"), "url": ipa and ipa["url"], "size": ipa and ipa["size"]},
        "windows": {
            "version": legacy_version,
            "display_version": a.version,
            "build": build_no,
            "min_build": next_min_build(_prev, build_no, required, "windows"),
            "url": (exe or zp or {}).get("url"),
            "installer_url": exe and exe["url"],
            "zip_url": zp and zp["url"],
            "size": (exe or zp or {}).get("size"),
            "sha256": (exe or zp or {}).get("sha256"),
        },
    },
}
# A platform without a new binary in this run (e.g. iOS still queued, published
# later by the publish_ios job) keeps its previous entry untouched.
_prev_pl = _prev.get("platforms") or {}
if a.web:
    latest["platforms"]["web"] = {"version": legacy_version, "display_version": a.version, "build": build_no, "min_build": next_min_build(_prev, build_no, required, "web"), "url": f"{pages}/app/"}
elif _prev_pl.get("web"):
    latest["platforms"]["web"] = _prev_pl["web"]
for _p, _has in (("android", apk), ("ios", ipa), ("windows", exe or zp)):
    if not _has and _prev_pl.get(_p):
        latest["platforms"][_p] = _prev_pl[_p]
_mins = [v.get("min_build") for v in latest["platforms"].values() if isinstance(v.get("min_build"), int)]
if _mins:
    # server-side lock (pg_cron reads the top level) must not run ahead of any platform
    latest["min_build"] = min(_mins)
# the top level always names the newest published build
if int(_prev0.get("build") or 0) > build_no:
    latest["version"] = _prev0.get("version", latest["version"])
    latest["build"] = int(_prev0["build"])
# keep the hand-edited "coming_soon" list (shown in the app's About page) across releases
if _prev.get("coming_soon"):
    latest["coming_soon"] = _prev["coming_soon"]
save(os.path.join(ddir, "latest.json"), latest)

# sidestore-source.json (AltStore / SideStore source format)
sp = os.path.join(ddir, "sidestore-source.json")
src = load(sp, {})
apps = src.get("apps") or [{}]
app = apps[0]
bundle = read("ios-bundle-id.txt", app.get("bundleIdentifier") or f"com.golddshop.{a.shop.replace('_', '')}")

# SideStore checks `buildVersion` against the IPA's CFBundleVersion (the
# pubspec `+N` build number), not the marketing version.
build = read("ios-build.txt", str(build_no or a.version))
# Only builds from the 1.0.0 reset on are listed (older entries carry higher
# version names with lower builds and would confuse SideStore), minus this one.
versions = [
    v for v in app.get("versions", [])
    if str(v.get("buildVersion", "")).isdigit() and int(v["buildVersion"]) >= RESET_BUILD and str(v.get("buildVersion")) != str(build)
]
if ipa:
    versions.insert(0, {
        "version": a.version,
        "buildVersion": build,
        "date": now,
        "downloadURL": ipa["url"],
        "size": ipa["size"],
        "minOSVersion": read("ios-min-os.txt", "13.0"),
        "localizedDescription": f"{name_ar} {a.version}",
    })
versions = versions[:10]
top = versions[0] if versions else {}
app.update({
    "name": name_ar,
    "bundleIdentifier": bundle,
    "developerName": name_ar,
    "subtitle": name_en,
    "localizedDescription": f"{name_ar} - {name_en}",
    "iconURL": f"{pages}/icon.png",
    "tintColor": "B8892B",
    "screenshotURLs": app.get("screenshotURLs", []),
    "versions": versions,
    # legacy single-version fields for older AltStore clients
    "version": top.get("version"),
    "versionDate": top.get("date"),
    "downloadURL": top.get("downloadURL"),
    "size": top.get("size"),
})
src.update({
    "name": name_ar,
    "identifier": f"{bundle}.source",
    "subtitle": name_en,
    "description": f"{name_ar}",
    "iconURL": f"{pages}/icon.png",
    "tintColor": "B8892B",
    "website": f"{pages}/",
    "sourceURL": f"{pages}/sidestore-source.json",
    "apps": [app],
    "news": src.get("news", []),
})
save(sp, src)
print("Updated manifests for", a.shop, a.version, f"build {build_no}", "REQUIRED" if required else "OPTIONAL", f"min_build {latest['min_build']}")
