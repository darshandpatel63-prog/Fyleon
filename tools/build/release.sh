#!/usr/bin/env bash
# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#
# Makes the zip of one test build and publishes it as a GitHub Release (docs/v3/34).
# No Actions artifacts are used and nothing is committed to the repository.
# Needs: git, python, gh (installed on GitHub's runners), and these variables, which the workflow sets:
#   GH_TOKEN, GH_REPO, GITHUB_RUN_NUMBER, GITHUB_SHA
# Run from anywhere. Usage: release.sh <android|windows> [how many old test builds to keep, default 3]
set -euo pipefail
PLATFORM="${1:?usage: release.sh android|windows [keep]}"
KEEP="${2:-3}"
case "$PLATFORM" in android|windows) ;; *) echo "Unknown platform: $PLATFORM"; exit 2 ;; esac
: "${GITHUB_RUN_NUMBER:?GITHUB_RUN_NUMBER is not set}"
: "${GITHUB_SHA:?GITHUB_SHA is not set}"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
PY=python3
command -v python3 >/dev/null 2>&1 || PY=python

FOLDER="releases/$PLATFORM"
TAG="build-${PLATFORM}-${GITHUB_RUN_NUMBER}"
ZIP="$FOLDER/RemoteLinkDesk-test-${GITHUB_RUN_NUMBER}-${PLATFORM}.zip"

echo "==> Making the zip for $PLATFORM"
$PY tools/build/make_zip.py "$PLATFORM" "$FOLDER" "$GITHUB_RUN_NUMBER"
[ -f "$ZIP" ] || { echo "ERROR: $ZIP was not created"; exit 1; }

ASSETS=("$ZIP")
if [ "$PLATFORM" = "android" ]; then
  # Also the plain .apk, so that the phone can install it without unzipping (same file as in direct/).
  APK="$(ls "$FOLDER"/*.apk | head -1)"
  [ -f "$APK" ] && ASSETS+=("$APK")
fi

echo "==> Publishing the GitHub Release $TAG"
gh release create "$TAG" "${ASSETS[@]}" \
  --target "$GITHUB_SHA" \
  --title "RemoteLinkDesk test build: $PLATFORM #$GITHUB_RUN_NUMBER" \
  --notes-file "$FOLDER/BUILD-INFO.txt" \
  --prerelease

echo "==> Keeping the newest $KEEP test builds of $PLATFORM; removing older ones"
OLD="$(gh release list --limit 100 --json tagName --jq '.[].tagName' | tr -d '\r' | grep "^build-${PLATFORM}-" | tail -n +"$((KEEP + 1))" || true)"
while IFS= read -r OLD_TAG; do
  [ -n "$OLD_TAG" ] || continue
  gh release delete "$OLD_TAG" --cleanup-tag --yes || echo "warning: could not remove $OLD_TAG"
done <<< "$OLD"
echo "Done. Open the Releases page of the repository on GitHub to download the files."
