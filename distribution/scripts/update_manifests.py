#!/usr/bin/env python3
"""Update distribution/<shop>/{sidestore-source,latest}.json after a release."""
import argparse, datetime, json, os, sys

ap = argparse.ArgumentParser()
ap.add_argument("--shop", required=True)
ap.add_argument("--version", required=True)
ap.add_argument("--tag", required=True)
ap.add_argument("--repo", required=True)  # owner/name
ap.add_argument("--assets", required=True)  # dir with built files
a = ap.parse_args()

root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ddir = os.path.join(root, "distribution", a.shop)
owner, name = a.repo.split("/")
pages = f"https://{owner}.github.io/{name}/{a.shop}"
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
    return {"file": fn, "url": f"{rel}/{fn}", "size": os.path.getsize(os.path.join(a.assets, fn))}


def read(fn, default):
    try:
        return open(os.path.join(a.assets, fn)).read().strip() or default
    except OSError:
        return default


shop_json = load(os.path.join(root, "shops", a.shop, "shop.json"), {})
name_ar = shop_json.get("name_ar", a.shop)
name_en = shop_json.get("name_en", a.shop)

apk = entry(find(".apk"))
ipa = entry(find(".ipa"))
exe = entry(find("-setup.exe"))
zp = entry(find("-windows.zip"))

# latest.json (consumed by the in-app update check and the download page)
latest = {
    "shop": a.shop,
    "name_ar": name_ar,
    "name_en": name_en,
    "version": a.version,
    "date": now,
    "release_page": f"https://github.com/{a.repo}/releases/tag/{a.tag}",
    "page_url": f"{pages}/",
    "sidestore_source": f"{pages}/sidestore-source.json",
    "platforms": {
        "android": {"version": a.version, "url": apk and apk["url"], "size": apk and apk["size"]},
        "ios": {"version": a.version, "url": ipa and ipa["url"], "size": ipa and ipa["size"]},
        "windows": {
            "version": a.version,
            "url": (exe or zp or {}).get("url"),
            "installer_url": exe and exe["url"],
            "zip_url": zp and zp["url"],
            "size": (exe or zp or {}).get("size"),
        },
    },
}
# keep the hand-edited "coming_soon" list (shown in the app's About page) across releases
_prev = load(os.path.join(ddir, "latest.json"), {})
if _prev.get("coming_soon"):
    latest["coming_soon"] = _prev["coming_soon"]
save(os.path.join(ddir, "latest.json"), latest)

# sidestore-source.json (AltStore / SideStore source format)
sp = os.path.join(ddir, "sidestore-source.json")
src = load(sp, {})
apps = src.get("apps") or [{}]
app = apps[0]
bundle = read("ios-bundle-id.txt", app.get("bundleIdentifier") or f"com.golddshop.{a.shop.replace('_', '')}")

def pubspec_build():
    """`+N` of pubspec's `version:` (the iOS CFBundleVersion), or None."""
    try:
        for line in open(os.path.join(root, "pubspec.yaml"), encoding="utf-8"):
            if line.startswith("version:") and "+" in line:
                return line.split("+", 1)[1].strip()
    except OSError:
        pass
    return None


# SideStore checks `buildVersion` against the IPA's CFBundleVersion (the
# pubspec `+N` build number), not the marketing version.
build = read("ios-build.txt", pubspec_build() or a.version)
versions = [v for v in app.get("versions", []) if v.get("version") != a.version]
for v in versions:
    # Older entries wrongly carried the marketing version; buildVersion is
    # optional, so drop a value that cannot be a CFBundleVersion of ours.
    if v.get("buildVersion") == v.get("version") and "." in str(v.get("version")):
        v.pop("buildVersion", None)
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
print("Updated manifests for", a.shop, a.version)
