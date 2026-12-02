#!/bin/bash
# UI compile check WITHOUT the Flutter SDK (D-084). Type-checks lib/ with the
# Dart analyzer against the REAL Flutter framework source (tag $FLUTTER_TAG,
# the same tag the build workflow uses) and the real engine `dart:ui` sources.
# Needs network: github.com. Needs the Dart SDK from setup.sh:
#   bash scripts/sandbox_verify/setup.sh      # once
#   bash scripts/sandbox_verify/ui_check.sh   # prints errors/warnings; exit 0 = clean
# What it proves: the code COMPILES against Flutter's API. What it does NOT
# prove: that it looks right or behaves right on a device.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
FLUTTER_TAG="${FLUTTER_TAG:-3.47.9}"
FL=/tmp/fl
PK=/tmp/uideps/pk
DEPS=/tmp/dl/pk
SDK=/tmp/dartsdk
export PATH="$SDK/bin:$PATH" HOME=/tmp/home

if [ ! -d "$FL/packages/flutter" ]; then
  rm -rf "$FL" && mkdir -p "$FL" && cd "$FL"
  git init -q && git remote add origin https://github.com/flutter/flutter.git
  git config core.sparseCheckout true && git sparse-checkout init --cone
  git sparse-checkout set packages/flutter engine/src/flutter/lib/ui
  git fetch -q --depth 1 --filter=blob:none origin tag "$FLUTTER_TAG"
  git checkout -q FETCH_HEAD
fi

if [ ! -d "$PK/flutter" ]; then
  mkdir -p /tmp/uideps/src "$PK" && cd /tmp/uideps/src
  git clone -q --depth 1 --filter=blob:none --sparse https://github.com/dart-lang/core.git core
  (cd core && git sparse-checkout set pkgs/characters)
  git clone -q --depth 1 --filter=blob:none --sparse https://github.com/material-foundation/material-color-utilities.git mcu
  (cd mcu && git sparse-checkout set dart)
  git clone -q --depth 1 https://github.com/google/vector_math.dart.git vm
  cp -r core/pkgs/characters "$PK/characters"
  cp -r mcu/dart "$PK/material_color_utilities"
  cp -r vm "$PK/vector_math"
  cp -r "$FL/packages/flutter" "$PK/flutter"
  for p in characters material_color_utilities vector_math flutter; do
    sed -i '/^resolution: workspace/d' "$PK/$p/pubspec.yaml"
  done
  # dart:ui is not a library of the plain Dart SDK: ship the engine's sources
  # as a package and point every `dart:ui` import of the framework copy at it.
  mkdir -p "$PK/ui_shim/lib" "$PK/sky_engine/lib"
  cp "$FL"/engine/src/flutter/lib/ui/*.dart "$PK/ui_shim/lib/"
  printf 'name: ui_shim\nversion: 0.0.1\nenvironment:\n  sdk: ^3.11.0-0\n' > "$PK/ui_shim/pubspec.yaml"
  printf 'name: sky_engine\nversion: 0.0.1\nenvironment:\n  sdk: ^3.11.0-0\n' > "$PK/sky_engine/pubspec.yaml"
  python3 - <<PY
import os, re
pk = "$PK"
p = pk + "/flutter/pubspec.yaml"
s = open(p).read()
s = re.sub(r"\ndev_dependencies:.*", "\n", s, flags=re.S)
s = s.replace("  sky_engine:\n    sdk: flutter", "  sky_engine:\n    path: ../sky_engine\n  ui_shim:\n    path: ../ui_shim")
open(p, "w").write(s)
for root, _, files in os.walk(pk + "/flutter/lib"):
    for f in files:
        if f.endswith(".dart"):
            q = os.path.join(root, f)
            t = open(q, encoding="utf-8").read()
            if "'dart:ui'" in t:
                open(q, "w", encoding="utf-8").write(t.replace("'dart:ui'", "'package:ui_shim/ui.dart'"))
PY
fi

# google_mobile_ads: type stub (adapters) + the widget classes, both from the
# real v9.1.0 signatures
rm -rf "$PK/gma" && mkdir -p "$PK/gma/lib"
printf 'name: google_mobile_ads\nversion: 0.0.0\nenvironment:\n  sdk: ^3.13.0\ndependencies:\n  flutter:\n    path: ../flutter\n' > "$PK/gma/pubspec.yaml"
python3 - <<PY
stub = open("$REPO/scripts/sandbox_verify/stubs/google_mobile_ads/lib/google_mobile_ads.dart", encoding="utf-8").read()
extra = open("$REPO/scripts/sandbox_verify/stubs/google_mobile_ads_ui_additions.dart.txt", encoding="utf-8").read()
stub = stub.replace("library;\n", "library;\n\nimport 'package:flutter/widgets.dart';\n", 1)
open("$PK/gma/lib/google_mobile_ads.dart", "w", encoding="utf-8").write(stub + extra)
PY

rm -rf /tmp/uicheck && mkdir -p /tmp/uicheck/lib
cp -r "$REPO/lib/." /tmp/uicheck/lib/
cp "$REPO/analysis_options.yaml" /tmp/uicheck/ 2>/dev/null || true
cat > /tmp/uicheck/pubspec.yaml <<YAML
name: tuviboo
publish_to: none
environment:
  sdk: ^3.13.0
dependencies:
  flutter:
    path: $PK/flutter
  cryptography:
    path: /tmp/crypto_src/cryptography
  google_mobile_ads:
    path: $PK/gma
  flutter_secure_storage:
    path: $REPO/scripts/sandbox_verify/stubs/flutter_secure_storage
dependency_overrides:
  ui_shim: {path: $PK/ui_shim}
  sky_engine: {path: $PK/sky_engine}
  characters: {path: $PK/characters}
  material_color_utilities: {path: $PK/material_color_utilities}
  vector_math: {path: $PK/vector_math}
  collection: {path: $DEPS/collection}
  crypto: {path: $DEPS/crypto}
  ffi: {path: $DEPS/ffi}
  meta: {path: $DEPS/meta}
  typed_data: {path: $DEPS/typed_data}
  convert: {path: $DEPS/convert}
YAML
cd /tmp/uicheck
dart pub get --offline > /tmp/uicheck_pub.log 2>&1 || { cat /tmp/uicheck_pub.log; exit 2; }
TARGETS="${*:-lib}"
set +e
dart analyze $TARGETS > /tmp/uicheck_result.log 2>&1
code=$?
set -e
grep -E "^\s*(error|warning)" /tmp/uicheck_result.log || true
tail -1 /tmp/uicheck_result.log
exit $code
