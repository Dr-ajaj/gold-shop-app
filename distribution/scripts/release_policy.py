#!/usr/bin/env python3
"""Release policy of a shop: is the new build REQUIRED (إجباري) or OPTIONAL (عادي)?

* `shops/<shop>/release.json` → {"required": true|false}; missing / unreadable
  file or key → required (the safe, pre-existing behaviour).
* The release workflow's manual input overrides it ("true" / "false"; "auto"
  or empty = use the file).

REQUIRED: latest.json `min_build` = the new build → older builds get the
blocking «تحديث مطلوب» gate + write lock, and pg_cron raises the server's
app_config.min_build. OPTIONAL: `min_build` stays where it was → older builds
only see the update dot / «تحديث جديد» sheet and keep working.

CLI: `release_policy.py --shop dar_dahab [--override auto|true|false]` prints
`true` or `false`.
"""
import argparse
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

_TRUE = {"true", "1", "yes", "required", "إجباري"}
_FALSE = {"false", "0", "no", "optional", "عادي"}


def parse_override(value):
    """"true"/"false" (any case, also yes/no/1/0) → bool; "auto", "" or None → None."""
    if value is None:
        return None
    if isinstance(value, bool):
        return value
    v = str(value).strip().lower()
    if v in ("", "auto", "release.json", "file"):
        return None
    if v in _TRUE:
        return True
    if v in _FALSE:
        return False
    raise ValueError(f"required must be true, false or auto (got {value!r})")


def _as_bool(v):
    if isinstance(v, bool):
        return v
    try:
        p = parse_override(v)
    except ValueError:
        return True
    return True if p is None else p


def file_required(shop, root=ROOT):
    """`required` of the shop's release.json (shops/<shop>, or saudi/<shop>); True when missing or unreadable."""
    d = "shops" if os.path.isdir(os.path.join(root, "shops", shop)) else "saudi"
    try:
        with open(os.path.join(root, d, shop, "release.json"), encoding="utf-8") as f:
            d = json.load(f)
    except (OSError, ValueError):
        return True
    if not isinstance(d, dict) or "required" not in d:
        return True
    return _as_bool(d["required"])


def release_required(shop, override=None, root=ROOT):
    """The override when it says true/false, else the shop's release.json."""
    o = parse_override(override)
    return file_required(shop, root) if o is None else o


def _int(v):
    try:
        return int(v)
    except (TypeError, ValueError):
        return 0


def next_min_build(prev, build, required, platform=None):
    """`min_build` for the new latest.json.

    REQUIRED → the new build. OPTIONAL → the previous manifest's min_build
    (the platform's, else the top-level one), or its previous build when it
    had none (old manifests: their newest build was required); the new build
    when nothing was published before. Never above the new build.
    """
    build = _int(build)
    if required:
        return build
    prev = prev if isinstance(prev, dict) else {}
    pp = ((prev.get("platforms") or {}).get(platform) or {}) if platform else {}
    for v in (pp.get("min_build"), prev.get("min_build"), pp.get("build"), prev.get("build")):
        n = _int(v)
        if n > 0:
            return min(n, build) if build > 0 else n
    return build


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--shop", required=True)
    ap.add_argument("--override", default="auto")
    a = ap.parse_args()
    print("true" if release_required(a.shop, a.override) else "false")
