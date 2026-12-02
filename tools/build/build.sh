#!/usr/bin/env bash
# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#
# Builds the RemoteLinkDesk TEST app for one system and puts the result in releases/<system>/.
# Called by .github/workflows/build.yml (so the workflow file does not need to change).
# Usage: build.sh android | windows | linux | macos | ios
set -euo pipefail
PLATFORM="${1:?usage: build.sh android|windows|linux|macos|ios}"
case "$PLATFORM" in android|windows|linux|macos|ios) ;; *) echo "Unknown platform: $PLATFORM"; exit 2 ;; esac

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
FLUTTER_TAG="${FLUTTER_TAG:-3.47.1}"
TMPD="$(cd "${RUNNER_TEMP:-/tmp}" && pwd)"
FLUTTER_HOME="$TMPD/flutter-sdk"
PY=python3
command -v python3 >/dev/null 2>&1 || PY=python
say() { echo "==> $*"; }

say "Installing Flutter $FLUTTER_TAG"
if [ ! -x "$FLUTTER_HOME/bin/flutter" ]; then
  if ! git clone --quiet --depth 1 --branch "$FLUTTER_TAG" https://github.com/flutter/flutter.git "$FLUTTER_HOME"; then
    echo "Tag $FLUTTER_TAG not found; using the stable branch instead"
    rm -rf "$FLUTTER_HOME"
    git clone --quiet --depth 1 --branch stable https://github.com/flutter/flutter.git "$FLUTTER_HOME"
  fi
fi
export PATH="$FLUTTER_HOME/bin:$PATH"
export FLUTTER_SUPPRESS_ANALYTICS=true CI=true
flutter --version
FLUTTER_VERSION="$(flutter --version 2>/dev/null | head -1)"

say "Copying language and brand files into the app"
mkdir -p app/assets/l10n app/assets/brand
cp shared/l10n/*.arb app/assets/l10n/

say "Creating the $PLATFORM project folder if it does not exist yet"
cd app
if [ ! -d "$PLATFORM" ]; then
  BK="$TMPD/app-backup"
  rm -rf "$BK"; mkdir -p "$BK"
  cp -r lib "$BK/lib"
  cp pubspec.yaml "$BK/pubspec.yaml"
  flutter create --org com.ddtechlabs --project-name remote_link_desk --platforms="$PLATFORM" .
  rm -rf lib; cp -r "$BK/lib" lib      # keep our own code, not the template's
  cp "$BK/pubspec.yaml" pubspec.yaml
  rm -rf test
fi
cd "$ROOT"

say "Applying icons, names and start colour"
$PY tools/build/apply_branding.py "$PLATFORM" "$ROOT" "$ROOT/app"

cd app
flutter pub get
OUT="$ROOT/releases/$PLATFORM"
rm -rf "$OUT"; mkdir -p "$OUT"

need() { [ -n "$1" ] || { echo "ERROR: build output not found"; exit 1; }; }

# The Rust core of the app (docs/v3/35): built first, so that a Rust problem stops the build early.
case "$PLATFORM" in
  android|windows) say "Building the Rust core"; bash "$ROOT/tools/build/build_rust.sh" "$PLATFORM" ;;
esac

case "$PLATFORM" in
  android)
    if [ -n "${JAVA_HOME_17_X64:-}" ]; then export JAVA_HOME="$JAVA_HOME_17_X64"; fi
    yes | flutter doctor --android-licenses >/dev/null 2>&1 || true
    # arm64 only: that is the phone of the owner and almost every phone since 2017. The Rust core is built for it.
    flutter build apk --release --target-platform android-arm64
    flutter build appbundle --release --target-platform android-arm64
    cp build/app/outputs/flutter-apk/app-release.apk "$OUT/RemoteLinkDesk-android-test.apk"
    cp build/app/outputs/bundle/release/app-release.aab "$OUT/RemoteLinkDesk-android-test.aab"
    ;;
  windows)
    flutter build windows --release
    # The program is always in build/windows/x64/runner/Release. (Before 2026-11-18 this used "find ... -name Release | head -1",
    # which could pick an empty Release folder of CMake and made an empty zip.)
    DIR="build/windows/x64/runner/Release"
    if [ ! -d "$DIR" ]; then DIR="$(find build/windows -type d -path '*runner/Release' 2>/dev/null | head -1 || true)"; fi
    need "$DIR"
    if ! ls "$DIR"/*.exe >/dev/null 2>&1; then echo "ERROR: no .exe found in $DIR"; exit 1; fi
    cp "$ROOT/target/release/rld_ffi.dll" "$DIR/rld_ffi.dll"
    $PY -c "import shutil,sys; shutil.make_archive(sys.argv[1],'zip',sys.argv[2])" "$OUT/RemoteLinkDesk-windows-test" "$DIR"
    ;;
  linux)
    sudo apt-get update -qq
    sudo apt-get install -y -qq clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev
    flutter build linux --release
    DIR="$(find build/linux -type d -name bundle | head -1)"; need "$DIR"
    $PY -c "import shutil,sys; shutil.make_archive(sys.argv[1],'gztar',sys.argv[2])" "$OUT/RemoteLinkDesk-linux-test" "$DIR"
    ;;
  macos)
    flutter build macos --release
    APP="$(find build/macos -maxdepth 6 -type d -name '*.app' | head -1)"; need "$APP"
    ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT/RemoteLinkDesk-macos-test.zip"
    ;;
  ios)
    flutter build ios --release --no-codesign
    APP="$(find build/ios -maxdepth 4 -type d -name 'Runner.app' | head -1)"; need "$APP"
    ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT/RemoteLinkDesk-ios-unsigned-test.zip"
    ;;
esac

cd "$ROOT"
$PY tools/build/package_release.py "$PLATFORM" "$OUT" "$FLUTTER_VERSION"
say "Done: $(ls "$OUT" | tr '\n' ' ')"
