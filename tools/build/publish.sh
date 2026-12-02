#!/usr/bin/env bash
# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
# Commits releases/<system>/ (and any newly generated app/<system> folder) straight to the branch.
# No artifacts are uploaded. Run from the repository root. Usage: publish.sh <system>
set -euo pipefail
PLATFORM="${1:?usage: publish.sh <system>}"
BRANCH="${PUBLISH_BRANCH:-${GITHUB_REF_NAME:-main}}"
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git add -A releases app
if git diff --cached --quiet; then
  echo "Nothing new to publish."
  exit 0
fi
git commit -q -m "Test build for $PLATFORM [skip ci]"
for attempt in 1 2 3 4; do
  if git push -q origin "HEAD:$BRANCH"; then
    echo "Published releases/$PLATFORM to $BRANCH."
    exit 0
  fi
  echo "Push failed (attempt $attempt). Updating and retrying..."
  git pull -q --rebase origin "$BRANCH" || true
done
echo "ERROR: could not publish after 4 attempts."
exit 1
