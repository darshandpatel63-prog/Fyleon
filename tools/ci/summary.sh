#!/usr/bin/env bash
# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
# Writes the run-page summary (GitHub "Summary" tab) from the results of run-all.sh.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP="${CI_TMP:-/tmp}"
RESULTS="$TMP/ci-results.txt"
RUSTLOG="$TMP/ci-rust.txt"
OUT="${GITHUB_STEP_SUMMARY:-/dev/stdout}"
{
  echo "## ci-check summary"
  echo ""
  echo "**Commit:** $(git -C "$ROOT" log -1 --format='%h %s' 2>/dev/null)"
  echo ""
  if [ ! -s "$RESULTS" ]; then
    echo "No results were recorded (the checks did not start)."
  else
    echo "| Part | What | Result | Detail |"
    echo "|---|---|---|---|"
    while IFS='|' read -r kind name status detail; do
      [ "$kind" = "overall" ] && continue
      echo "| $kind | $name | $status | $detail |"
    done < "$RESULTS"
    echo ""
    overall="$(grep '^overall|' "$RESULTS" | tail -1 | cut -d'|' -f3)"
    echo "**Overall: ${overall:-unknown}**"
  fi
  # If cargo generated a lockfile that is not committed, show it FIRST so it can be copied once.
  for lock in Cargo.lock shared/quic/Cargo.lock; do
    if [ -f "$ROOT/$lock" ] && ! git -C "$ROOT" ls-files --error-unmatch "$lock" >/dev/null 2>&1; then
      size="$(wc -c < "$ROOT/$lock")"
      if [ "$size" -lt 90000 ]; then
        echo ""
        echo "### One-time step: $lock is not committed yet"
        echo "Do NOT copy the test list. Tap the line that starts with a small arrow below, tap the Copy icon of the box that opens, then in the repository use Add file > Create new file, type the name $lock (the slashes make the folders), paste, Commit."
        echo ""
        echo "<details><summary>OPEN HERE: the $lock text to copy</summary>"
        echo ""
        echo '```'
        cat "$ROOT/$lock"
        echo '```'
        echo ""
        echo "</details>"
      fi
    fi
  done
  if [ -s "$RUSTLOG" ]; then
    echo ""
    echo "### Rust crates"
    echo '```'
    awk '/^ +Running /{match($0,/deps\/[a-z_0-9]+/); cur=substr($0,RSTART+5,RLENGTH-5); next}
         /^ +Doc-tests/{cur=""; next}
         /^test result:/{ if(cur!=""){print cur": "$0}; cur=""; next}
         /^error/{print $0}
         /panicked/{print $0; if ((getline nxt) > 0) print "    " nxt; next}
         /FAILED/{print $0}' "$RUSTLOG"
    echo '```'
  fi
  ISOLOG="$TMP/ci-rust-isolated.txt"
  if [ -s "$ISOLOG" ]; then
    echo ""
    echo "### Rust crates (isolated)"
    echo '```'
    awk '/^== /{print $0; next}
         /^ +Running /{match($0,/deps\/[a-z_0-9]+/); cur=substr($0,RSTART+5,RLENGTH-5); next}
         /^ +Doc-tests/{cur=""; next}
         /^test result:/{ if(cur!=""){print cur": "$0}; cur=""; next}
         /FAILED|panicked/{print $0}' "$ISOLOG"
    echo '```'
    if grep -q '^error' "$ISOLOG"; then
      echo ""
      echo "<details><summary>Compiler errors of the isolated crates</summary>"
      echo ""
      echo '```'
      grep -E -A7 '^error' "$ISOLOG" | head -150
      echo '```'
      echo ""
      echo "</details>"
    fi
  fi
} >> "$OUT"
