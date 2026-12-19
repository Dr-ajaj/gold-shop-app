#!/usr/bin/env bash
# Publish the download site to the public site repo (Dr-ajaj/dr-ajaj.github.io).
#
# The code repo is private; GitHub Pages is served from the public site repo,
# branch main, root. Each publish replaces the site with ONE fresh commit
# (force push), so old app binaries never pile up in its history.
#
#   distribution/<shop_id>/   -> <slug>/        (slug = shop id without "_")
#   new binaries (optional)   -> <slug>/dl/      (replaces that shop's dl/)
#   binaries of other shops   -> kept as they are
#   <slug>/app/ (PWA)         -> kept as it is, unless a new web build is given
#   <slug>/tv/  (TV screen)   -> shops/<shop>/screen/, else kept as it is
#
# Usage: publish_site.sh [SHOP ASSETS_DIR [WEB_DIR]]
# Needs: env SITE_TOKEN (fine-grained token: Contents read/write on the site repo only).
set -euo pipefail

SITE_REPO="${SITE_REPO:-https://github.com/Dr-ajaj/dr-ajaj.github.io.git}"
SHOP="${1:-}"
ASSETS="${2:-}"
WEB="${3:-}"
root="$(cd "$(dirname "$0")/../.." && pwd)"
work="$(mktemp -d)"

if [ -z "${SITE_TOKEN:-}" ]; then
  echo "SITE_TOKEN secret is missing"; exit 1
fi
# Token goes in an auth header (never in a URL or the log).
auth="AUTHORIZATION: basic $(printf 'x-access-token:%s' "$SITE_TOKEN" | base64 -w0)"
gitauth() { git -c http.https://github.com/.extraheader="$auth" "$@"; }

# Current site (for the binaries already published).
gitauth clone --depth 1 -b main "$SITE_REPO" "$work/old" 2>/dev/null || mkdir -p "$work/old"

site="$work/site"
mkdir -p "$site"
cp -R "$root/distribution/." "$site/"
rm -rf "$site/scripts" "$site/windows"
for d in "$site"/*/; do
  n="$(basename "$d")"
  s="${n//_/}"
  [ "$n" = "$s" ] || mv "$site/$n" "$site/$s"
  # keep this shop's published binaries unless new ones are given
  if [ -d "$work/old/$s/dl" ]; then cp -R "$work/old/$s/dl" "$site/$s/dl"; fi
  # keep this shop's PWA (web build) unless a new one is given below
  if [ -d "$work/old/$s/app" ]; then cp -R "$work/old/$s/app" "$site/$s/app"; fi
  # shop TV screen page (<slug>/tv/): from shops/<shop>/screen/ when it
  # exists, else keep the one already on the site
  if [ -d "$root/shops/$n/screen" ]; then
    rm -rf "$site/$s/tv"; mkdir -p "$site/$s/tv"; cp -R "$root/shops/$n/screen/." "$site/$s/tv/"
  elif [ -d "$work/old/$s/tv" ]; then cp -R "$work/old/$s/tv" "$site/$s/tv"; fi
  # release videos («شو الجديد», <slug>/whats-new/<version>.mp4): keep every
  # video already on the site; ones in distribution/<shop>/whats-new/ are added
  # or replace the old file of the same name (never deleted by a release).
  if [ -d "$work/old/$s/whats-new" ]; then
    mkdir -p "$site/$s/whats-new"
    cp -Rn "$work/old/$s/whats-new/." "$site/$s/whats-new/"
  fi
done
# keep any other folder already on the site that is not a shop (e.g. the
# developer hub PWA), so a shop release never deletes it.
for d in "$work/old"/*/; do
  [ -d "$d" ] || continue
  n="$(basename "$d")"
  [ -e "$site/$n" ] || cp -R "$d" "$site/$n"
done
if [ -n "$SHOP" ] && [ -n "$ASSETS" ]; then
  s="${SHOP//_/}"
  mkdir -p "$site/$s/dl"
  for f in "$ASSETS"/*.apk "$ASSETS"/*.ipa "$ASSETS"/*.exe "$ASSETS"/*.zip; do
    [ -f "$f" ] && cp "$f" "$site/$s/dl/"
  done
  # keep only binaries still referenced by latest.json / sidestore-source.json
  python3 - "$site/$s" <<'PY'
import json, os, sys
d = sys.argv[1]
refs = set()
for fn in ("latest.json", "sidestore-source.json"):
    try:
        txt = open(os.path.join(d, fn), encoding="utf-8").read()
    except OSError:
        continue
    for part in txt.split('"'):
        if "/dl/" in part:
            refs.add(part.rsplit("/", 1)[-1])
dl = os.path.join(d, "dl")
for f in os.listdir(dl):
    if f not in refs:
        os.remove(os.path.join(dl, f))
PY
fi
if [ -n "$SHOP" ] && [ -n "$WEB" ] && [ -f "$WEB/index.html" ]; then
  s="${SHOP//_/}"
  rm -rf "$site/$s/app"
  mkdir -p "$site/$s/app"
  cp -R "$WEB/." "$site/$s/app/"
  echo "PWA updated: $s/app/"
fi
touch "$site/.nojekyll"

cd "$site"
git init -q -b main
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git add -A
git commit -qm "site $(date -u +%Y-%m-%dT%H:%MZ)"
gitauth push -f "$SITE_REPO" main
echo "Published to $SITE_REPO"
