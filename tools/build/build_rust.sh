#!/usr/bin/env bash
# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#
# Builds the Rust library of the app (crate rld-ffi, docs/v3/35) for one system and puts it where the
# app build picks it up. Called by build.sh before "flutter build". Needs Rust (installed on GitHub's
# runners). No extra tool is installed: for Android the linker of the Android NDK that the runner
# already has is used directly.
# Usage: build_rust.sh android | windows
set -euo pipefail
PLATFORM="${1:?usage: build_rust.sh android|windows}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
say() { echo "==> $*"; }

command -v cargo >/dev/null 2>&1 || { echo "ERROR: cargo (Rust) is not installed on this machine"; exit 1; }
rustc --version

case "$PLATFORM" in
  android)
    TARGET="aarch64-linux-android"
    say "Adding the Rust target $TARGET"
    rustup target add "$TARGET"
    NDK="${ANDROID_NDK_LATEST_HOME:-${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}}"
    if [ -z "$NDK" ] || [ ! -d "$NDK" ]; then
      SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/local/lib/android/sdk}}"
      NDK="$(ls -d "$SDK"/ndk/* 2>/dev/null | sort -V | tail -1 || true)"
    fi
    [ -n "$NDK" ] && [ -d "$NDK" ] || { echo "ERROR: the Android NDK was not found (ANDROID_NDK_LATEST_HOME is not set and there is no ndk folder in the SDK)"; exit 1; }
    BIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"
    CLANG="$BIN/aarch64-linux-android24-clang"
    [ -x "$CLANG" ] || { echo "ERROR: the NDK compiler was not found: $CLANG"; exit 1; }
    say "Using the NDK in $NDK"
    export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$CLANG"
    export CC_aarch64_linux_android="$CLANG"
    export AR_aarch64_linux_android="$BIN/llvm-ar"
    # 16 KB page alignment: newer Android phones need it, older ones do not mind.
    export RUSTFLAGS="${RUSTFLAGS:-} -C link-arg=-Wl,-z,max-page-size=16384"
    say "Building rld-ffi for Android (arm64)"
    cargo build --release --locked --target "$TARGET" -p rld-ffi
    LIB="target/$TARGET/release/librld_ffi.so"
    [ -f "$LIB" ] || { echo "ERROR: $LIB was not built"; exit 1; }
    DEST="app/android/app/src/main/jniLibs/arm64-v8a"
    mkdir -p "$DEST"
    cp "$LIB" "$DEST/librld_ffi.so"
    say "Copied the library to $DEST ($(wc -c < "$DEST/librld_ffi.so") bytes)"
    ;;
  windows)
    say "Building rld-ffi for Windows (x64)"
    cargo build --release --locked -p rld-ffi
    LIB="target/release/rld_ffi.dll"
    [ -f "$LIB" ] || { echo "ERROR: $LIB was not built"; exit 1; }
    say "Built $LIB ($(wc -c < "$LIB") bytes); build.sh puts it next to the program"
    ;;
  *)
    echo "The Rust library is built for android and windows only (got: $PLATFORM)"
    exit 2
    ;;
esac
