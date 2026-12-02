#!/bin/bash
# Sandbox verification harness (D-059). Needs network access to
# conda.anaconda.org, github.com, pypi.org. Run once per sandbox:
#   bash scripts/sandbox_verify/setup.sh
# Then:
#   bash scripts/sandbox_verify/run_tests.sh [test/file_test.dart ...]
# Result goes to /tmp/check (a scratch copy of the repo; the repo is untouched).
set -euo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SDK=/tmp/dartsdk
DEPS=/tmp/dl/pk
CRYPTO=/tmp/crypto_src
SHIM="$REPO/scripts/sandbox_verify/flutter_test_shim"

if [ ! -x "$SDK/bin/dart" ]; then
  pip install zstandard --break-system-packages -q
  URL=$(python3 - <<'PY'
import json, urllib.request
d = json.load(urllib.request.urlopen("https://conda.anaconda.org/conda-forge/linux-64/current_repodata.json"))
hits = [fn for sec in ("packages.conda",) for fn, m in d[sec].items() if m["name"] == "dart-sdk"]
print("https://conda.anaconda.org/conda-forge/linux-64/" + sorted(hits)[-1])
PY
)
  curl -s -o /tmp/dart.conda "$URL"
  mkdir -p "$SDK"
  python3 - <<'PY'
import zipfile, zstandard, tarfile
z = zipfile.ZipFile("/tmp/dart.conda")
pkg = [n for n in z.namelist() if n.startswith("pkg-") and n.endswith(".tar.zst")][0]
with z.open(pkg) as f, zstandard.ZstdDecompressor().stream_reader(f) as r:
    tarfile.open(fileobj=r, mode="r|").extractall("/tmp/dartsdk")
PY
  chmod +x "$SDK"/bin/*
  # the conda package lacks this file; the analyzer needs it
  "$SDK/bin/dart" --version 2>&1 | sed -n 's/.*version: \([0-9.]*\).*/\1/p' | tr -d '\n' > "$SDK/version"
fi

if [ ! -d "$CRYPTO/cryptography" ]; then
  git clone -q --depth 1 --branch cryptography-v2.9.0 https://github.com/dint-dev/cryptography.git "$CRYPTO"
fi
if [ ! -d "$DEPS/meta" ]; then
  mkdir -p /tmp/dl "$DEPS"
  git clone -q --depth 1 --filter=blob:none --sparse https://github.com/dart-lang/core.git /tmp/dl/core
  (cd /tmp/dl/core && git sparse-checkout set pkgs/collection pkgs/crypto pkgs/typed_data pkgs/convert)
  git clone -q --depth 1 --filter=blob:none --sparse https://github.com/dart-lang/native.git /tmp/dl/native
  (cd /tmp/dl/native && git sparse-checkout set pkgs/ffi)
  git clone -q --depth 1 --filter=blob:none --sparse https://github.com/dart-lang/sdk.git /tmp/dl/sdk
  (cd /tmp/dl/sdk && git sparse-checkout set pkg/meta)
  for p in core/pkgs/collection core/pkgs/crypto core/pkgs/typed_data core/pkgs/convert native/pkgs/ffi sdk/pkg/meta; do
    cp -r "/tmp/dl/$p" "$DEPS/$(basename "$p")"
  done
  sed -i '/^resolution: workspace/d' "$DEPS/ffi/pubspec.yaml" "$DEPS/meta/pubspec.yaml"
fi

mkdir -p /tmp/check/tool /tmp/home
cat > /tmp/check/pubspec.yaml <<YAML
name: tuviboo
publish_to: none
environment:
  sdk: ^3.13.0
dependencies:
  cryptography:
    path: $CRYPTO/cryptography
  # type-only stub of the ad plugin (signatures from the real v9.1.0 source)
  google_mobile_ads:
    path: $REPO/scripts/sandbox_verify/stubs/google_mobile_ads
  # type-only stub of the secure-storage plugin (signatures from the real
  # v11.2.0 source)
  flutter_secure_storage:
    path: $REPO/scripts/sandbox_verify/stubs/flutter_secure_storage
dev_dependencies:
  flutter_test:
    path: $SHIM
dependency_overrides:
  collection: {path: $DEPS/collection}
  crypto: {path: $DEPS/crypto}
  ffi: {path: $DEPS/ffi}
  meta: {path: $DEPS/meta}
  typed_data: {path: $DEPS/typed_data}
  convert: {path: $DEPS/convert}
YAML
echo "ok: harness ready. Next: bash scripts/sandbox_verify/run_tests.sh"
