#!/usr/bin/env bash
# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#
# Universal check runner. The workflow .github/workflows/ci-check.yml only calls this
# script, so the workflow file never has to change when tests or crates are added.
#
# It FINDS tests by itself:
#   * every folder under tools/ that has test_*.py files   -> python unittest discover
#   * every tools/*/check.py                                -> run it
#   * Cargo.toml at the root                                -> cargo test --workspace
#   * pubspec.yaml / gradlew                                -> noted (steps to be added here later)
# Every part runs even if an earlier one fails. Exit code is 1 if anything failed.
#
# Usage: run-all.sh [scope]     scope = all (default) | python | rust
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT" || exit 1
SCOPE="${1:-all}"
TMP="${CI_TMP:-/tmp}"
RESULTS="$TMP/ci-results.txt"
RUSTLOG="$TMP/ci-rust.txt"
: > "$RESULTS"
: > "$RUSTLOG"
FAILED=0

record() { echo "$1|$2|$3|$4" >> "$RESULTS"; }
want() { [ "$SCOPE" = "all" ] || [ "$SCOPE" = "$1" ]; }

echo "Commit: $(git log -1 --format='%h %s' 2>/dev/null)"
echo "Scope: $SCOPE"

if want python; then
  dirs="$(find tools -name 'test_*.py' -printf '%h\n' 2>/dev/null | sort -u)"
  if [ -z "$dirs" ]; then
    record python none SKIP "no test_*.py files found"
  fi
  for d in $dirs; do
    echo "=== python tests in $d"
    if (cd "$d" && python3 -m unittest discover -s . -p 'test_*.py' -v) > "$TMP/ci-step.txt" 2>&1; then st=PASS; else st=FAIL; FAILED=1; fi
    cat "$TMP/ci-step.txt"
    record python-tests "$d" "$st" "$(grep -E '^Ran ' "$TMP/ci-step.txt" | tail -1)"
  done
  for c in tools/*/check.py; do
    [ -f "$c" ] || continue
    d="$(dirname "$c")"
    echo "=== check script $c"
    if (cd "$d" && python3 check.py) > "$TMP/ci-step.txt" 2>&1; then st=PASS; else st=FAIL; FAILED=1; fi
    cat "$TMP/ci-step.txt"
    record check-script "$c" "$st" "$(tail -1 "$TMP/ci-step.txt")"
  done
fi

if want rust && [ -f Cargo.toml ]; then
  if command -v cargo >/dev/null 2>&1; then
    echo "=== $(rustc --version) / $(cargo --version)"
    LOCKFLAG=""
    LOCKNOTE=""
    if git ls-files --error-unmatch Cargo.lock >/dev/null 2>&1; then
      LOCKFLAG="--locked"
      LOCKNOTE="Cargo.lock committed (builds are pinned)"
    else
      LOCKNOTE="NO Cargo.lock committed yet (library versions float); copy it from the Summary"
    fi
    if cargo test $LOCKFLAG --workspace --no-fail-fast > "$RUSTLOG" 2>&1; then st=PASS; else st=FAIL; FAILED=1; fi
    cat "$RUSTLOG"
    record rust-tests workspace "$st" "$(rustc --version)"
    record info cargo-lock NOTE "$LOCKNOTE"
    # Isolated crates: own Cargo.lock, not part of the workspace, so a problem there cannot hide
    # the results above. A failure still makes the overall result FAIL.
    ISOLOG="$TMP/ci-rust-isolated.txt"
    : > "$ISOLOG"
    for d in shared/quic; do
      if [ -f "$d/Cargo.toml" ]; then
        ISOFLAG=""
        if git ls-files --error-unmatch "$d/Cargo.lock" >/dev/null 2>&1; then ISOFLAG="--locked"; fi
        echo "=== isolated crate $d"
        if (cd "$d" && cargo test $ISOFLAG --no-fail-fast) > "$TMP/ci-rust-iso-one.txt" 2>&1; then st=PASS; else st=FAIL; FAILED=1; fi
        cat "$TMP/ci-rust-iso-one.txt"
        { echo "== $d"; cat "$TMP/ci-rust-iso-one.txt"; } >> "$ISOLOG"
        record rust-tests "$d (isolated)" "$st" "own Cargo.lock"
      fi
    done
    if cargo fmt --version >/dev/null 2>&1; then
      if cargo fmt --all -- --check > "$TMP/ci-fmt.txt" 2>&1; then
        record info rustfmt CLEAN ""
      else
        record info rustfmt DIFFERENCES "$(wc -l < "$TMP/ci-fmt.txt") log lines, not blocking"
      fi
    fi
  else
    record rust-tests workspace SKIP "cargo is not installed here"
  fi
fi

if want all; then
  if [ -n "$(find . -name pubspec.yaml -not -path './.git/*' -print -quit 2>/dev/null)" ]; then
    record flutter app NOTE "Flutter project found; its test step is not written yet (add it to tools/ci/run-all.sh)"
  fi
  if [ -n "$(find . -name gradlew -not -path './.git/*' -print -quit 2>/dev/null)" ]; then
    record android app NOTE "Gradle project found; its test step is not written yet (add it to tools/ci/run-all.sh)"
  fi
fi

if [ "$FAILED" = 0 ]; then record overall all PASS ""; else record overall all FAIL ""; fi
echo "Overall: $([ "$FAILED" = 0 ] && echo PASS || echo FAIL)"
exit "$FAILED"
