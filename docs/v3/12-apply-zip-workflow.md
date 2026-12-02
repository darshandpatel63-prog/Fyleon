# The one workflow: apply an uploaded zip (G37-G39)

**File to create in GitHub:** `.github/workflows/apply-zip-update.yml` (delivered separately with the zip; full text is also below so a new chat can recreate it).

## What it does

1. Starts when a file ending in `.zip` is pushed to the **root of the `main` branch** (or when you press *Run workflow* manually).
2. Opens every zip and puts each file at the **same path inside the repository**:
   - new file: created, with its folders;
   - existing file: **overwritten** (updated);
   - files not in the zip: **never deleted**.
3. When everything succeeded, the zip is **deleted from the repository** and one commit is pushed.
4. If anything fails, **nothing is committed and the zip stays**, so you can fix and retry.

## How to use (from a phone)

1. Open the repo on github.com, **Add file, Upload files**, choose the zip that Claude gave you, commit to `main`.
2. Open the **Actions** tab, watch "Apply uploaded zip update". It takes under a minute.
3. The zip disappears and the files are in place. The run summary lists new, updated, unchanged and skipped files.

The zip must contain the files **directly at its top level** (like `README.md`, `docs/...`). A single wrapper folder named like `RepoName-main/` is removed automatically.

## Safety built in (tested locally with 3 cases)

| Protection | Behaviour |
|---|---|
| Path traversal (`../x`, absolute paths, drive letters) | Whole run fails, nothing changes |
| Symlinks | Skipped |
| `.git/` | Never touched |
| `.github/workflows/` | **Never touched** by this workflow (GitHub does not let the default token change workflows). A skipped list is shown in the summary. To change a workflow file, upload it by hand in the web editor |
| Size limits | 400 MB unpacked, 100 MB per file, 20,000 files |
| Corrupt zip | Fails before changing anything |
| Third-party actions | None; only plain `git` and `python3` |
| Storage | No artifacts and no cache, so it adds **0 bytes** to the Actions storage that is already full |
| Permissions | `contents: write` only |
| Concurrency | One run at a time |
| Loops | The cleanup commit is pushed with the default token, which does not start workflows; if it did, the next run finds no zip and exits |

## Notes and limits

- If `main` has **branch protection** that forbids direct pushes, the push step fails; allow GitHub Actions to push or use a different branch rule.
- Repository setting needed: **Settings, Actions, General, Workflow permissions, Read and write permissions** (the file also asks for `contents: write`).
- Browser upload limit on github.com is about 25 MB per file; the repo zip is far smaller.
- Because the workflow deletes nothing except the zip, **removing a file from the repo** needs a manual delete.
- Tested: new file, updated file, unchanged file, protected path, wrapper folder, unsafe path, no-zip case.

## Full text of the workflow

```yaml
# Apply uploaded zip update
# Put this file at: .github/workflows/apply-zip-update.yml
#
# What it does (the ONLY workflow in this repository for now):
#   1. Runs when a *.zip file is pushed to the ROOT of the main branch.
#   2. Opens every zip safely and copies each file to its own path:
#        - new file      -> created at the same path
#        - existing file -> overwritten (updated)
#        - files that are not in the zip are never deleted
#   3. After everything succeeded, the zip is deleted from the repository automatically.
#   4. If anything fails, nothing is committed and the zip stays so you can retry.
#
# Safety rules built in: no path traversal, no symlinks, no .git folder,
# .github/workflows/ is never touched (GitHub does not allow the default token to change it),
# size limits, no third-party actions (only plain git + python3), no artifacts, no cache.

name: Apply uploaded zip update

on:
  push:
    branches: [main]
    paths:
      - '*.zip'
  workflow_dispatch:

permissions:
  contents: write

concurrency:
  group: apply-zip-update
  cancel-in-progress: false

jobs:
  apply:
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - name: Apply zip file(s) to the repository
        env:
          GITHUB_TOKEN: ${{ github.token }}
        run: |
          set -euo pipefail
          BRANCH="${GITHUB_REF_NAME:-main}"
          CLONE_URL="${CLONE_URL:-https://x-access-token:${GITHUB_TOKEN}@github.com/${GITHUB_REPOSITORY}.git}"
          WORK="${RUNNER_TEMP:-/tmp}/apply-zip-repo"
          rm -rf "$WORK"
          git clone --quiet --depth 1 --branch "$BRANCH" "$CLONE_URL" "$WORK"
          cd "$WORK"

          shopt -s nullglob
          zips=( *.zip )
          if [ ${#zips[@]} -eq 0 ]; then
            echo "No zip file in the repository root. Nothing to do."
            exit 0
          fi
          echo "Found zip file(s): ${zips[*]}"

          export REPO_DIR="$WORK"
          python3 - <<'PY'
          import os, sys, zipfile, pathlib, stat

          ROOT = pathlib.Path(os.environ["REPO_DIR"]).resolve()
          REPO_NAME = os.environ.get("GITHUB_REPOSITORY", "repo").split("/")[-1].lower()
          SUMMARY = os.environ.get("GITHUB_STEP_SUMMARY")
          MAX_FILES = 20000
          MAX_TOTAL = 400 * 1024 * 1024      # 400 MB uncompressed
          MAX_ONE = 100 * 1024 * 1024        # 100 MB per file (GitHub hard limit)
          SKIP_PREFIX = (".git/", ".github/workflows/")
          SKIP_NAMES = {".DS_Store", "Thumbs.db"}

          def clean(name):
              n = name.replace("\\", "/")
              while n.startswith("./"):
                  n = n[2:]
              return n

          def unsafe(n):
              if not n or n.startswith("/") or (len(n) > 1 and n[1] == ":"):
                  return True
              return any(p == ".." for p in n.split("/"))

          lines = []
          def log(msg):
              print(msg)
              lines.append(msg)

          added = updated = same = skipped = 0
          zips = sorted(p for p in ROOT.glob("*.zip") if p.is_file())
          for zpath in zips:
              log(f"## {zpath.name}")
              with zipfile.ZipFile(zpath) as zf:
                  bad = zf.testzip()
                  if bad:
                      sys.exit(f"ERROR: corrupt entry '{bad}' in {zpath.name}")
                  infos = [i for i in zf.infolist() if not i.is_dir()]
                  if len(infos) > MAX_FILES:
                      sys.exit("ERROR: too many files in zip")
                  if sum(i.file_size for i in infos) > MAX_TOTAL:
                      sys.exit("ERROR: zip is too large when unpacked")
                  names = [clean(i.filename) for i in infos]
                  for n in names:
                      if unsafe(n):
                          sys.exit(f"ERROR: unsafe path in zip: {n!r}")
                  # strip one wrapper folder such as RepoName-main/
                  strip = ""
                  tops = {n.split("/")[0] for n in names if "/" in n}
                  rootfiles = [n for n in names if "/" not in n]
                  if len(tops) == 1 and not rootfiles:
                      top = next(iter(tops))
                      tl = top.lower()
                      if tl.endswith(("-main", "-master")) or tl == REPO_NAME:
                          strip = top + "/"
                          log(f"- wrapper folder '{top}/' removed")
                  for info, n in zip(infos, names):
                      rel = n[len(strip):] if strip and n.startswith(strip) else n
                      if not rel or rel.split("/")[-1] in SKIP_NAMES or rel.startswith("__MACOSX/"):
                          continue
                      mode = (info.external_attr >> 16) & 0o170000
                      if mode == stat.S_IFLNK:
                          log(f"- skipped symlink: {rel}")
                          skipped += 1
                          continue
                      if any(rel == p.rstrip("/") or rel.startswith(p) for p in SKIP_PREFIX):
                          log(f"- skipped protected path: {rel}")
                          skipped += 1
                          continue
                      if info.file_size > MAX_ONE:
                          sys.exit(f"ERROR: file too large: {rel}")
                      dest = (ROOT / rel).resolve()
                      if ROOT not in dest.parents:
                          sys.exit(f"ERROR: path escapes repository: {rel}")
                      if dest.suffix.lower() == ".zip" and dest.parent == ROOT:
                          log(f"- skipped nested root zip: {rel}")
                          skipped += 1
                          continue
                      data = zf.read(info)
                      if dest.is_dir():
                          sys.exit(f"ERROR: '{rel}' is a folder in the repository")
                      if dest.exists():
                          if dest.read_bytes() == data:
                              same += 1
                              continue
                          updated += 1
                          log(f"- updated: {rel}")
                      else:
                          added += 1
                          log(f"- new:     {rel}")
                      dest.parent.mkdir(parents=True, exist_ok=True)
                      dest.write_bytes(data)

          log("")
          log(f"**Result:** {added} new, {updated} updated, {same} unchanged, {skipped} skipped.")
          if SUMMARY:
              with open(SUMMARY, "a", encoding="utf-8") as f:
                  f.write("\n".join(lines) + "\n")
          PY

          # Everything above succeeded: delete the zip(s) and commit.
          git config user.name "github-actions[bot]"
          git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
          for z in "${zips[@]}"; do git rm -q -f -- "$z"; done
          git add -A
          git commit -q -m "Apply update from ${zips[*]} and remove the zip [skip ci]"
          for attempt in 1 2 3; do
            if git push -q origin "HEAD:${BRANCH}"; then
              echo "Pushed. Zip removed."
              exit 0
            fi
            echo "Push failed (attempt $attempt). Retrying after rebase..."
            git pull -q --rebase origin "${BRANCH}" || true
          done
          echo "ERROR: could not push after 3 attempts. Zip was NOT removed on the server."
          exit 1
```
