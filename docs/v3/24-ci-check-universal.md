# Universal ci-check (version 4)

**Problem:** every time a test file or crate was added, the owner had to edit `.github/workflows/ci-check.yml` by hand.
**Fix:** the workflow is now only a "door". All logic lives in the repository, in `tools/ci/run-all.sh` and `tools/ci/summary.sh`, and arrives with the normal zip. The owner replaces the workflow file **one last time**.

## What the scripts find by themselves

| Found | Action |
|---|---|
| Any folder under `tools/` with `test_*.py` | Python `unittest discover` in that folder |
| Any `tools/*/check.py` | Runs it (for example the language-file checker) |
| `Cargo.toml` at the root | `cargo test --workspace --no-fail-fast` and an informational format check; per-crate results on the Summary page |
| `pubspec.yaml` or `gradlew` anywhere | A NOTE that the Flutter or Gradle step is not written yet (to be added inside `run-all.sh`, not in the workflow) |

Every part runs even if an earlier one fails; the overall result is FAIL if any part failed. Missing `cargo` gives SKIP, not FAIL. The Summary page shows the commit, a table of parts and the result of every Rust crate, so **one screenshot** of the Summary is enough.

## Rules

* Add new checks by editing `tools/ci/run-all.sh` (it is updated by the zip). Do **not** add steps to the workflow.
* The workflow still uploads nothing, caches nothing, uses no third-party action, and starts only by hand ("Run workflow"; the `scope` choice is `all`, `python` or `rust`).
* The workflow is the only thing that would need another edit if something very different is needed, such as secrets or artifacts (both are not allowed now).
* Tested locally: scope python, scope all without cargo (SKIP), a deliberately failing test (FAIL, exit code 1, other parts still ran), the summary output, and the workflow steps from a fresh clone.

## Full text of the workflow (`.github/workflows/ci-check.yml`)

```yaml
# ci-check (version 4, UNIVERSAL). Put this at .github/workflows/ci-check.yml.
#
# You should not need to edit this file again. It is only a "door": it fetches the code and runs
# tools/ci/run-all.sh and tools/ci/summary.sh from the repository. New tests and new crates are
# found by those scripts, and the scripts are updated by the normal zip.
#
# Starts ONLY when you press "Run workflow". Uploads NO artifact, makes NO cache, uses no
# third-party action (adds 0 MB to the Actions storage). Pinned to Ubuntu 24.04.
name: ci-check

on:
  workflow_dispatch:
    inputs:
      scope:
        description: "What to check"
        required: false
        default: all
        type: choice
        options:
          - all
          - python
          - rust

permissions:
  contents: read

jobs:
  check:
    runs-on: ubuntu-24.04
    timeout-minutes: 30
    steps:
      - name: Get the code (plain git, no third-party action)
        env:
          GITHUB_TOKEN: ${{ github.token }}
        run: |
          git clone --quiet --depth 1 --branch "${GITHUB_REF_NAME:-main}" \
            "https://x-access-token:${GITHUB_TOKEN}@github.com/${GITHUB_REPOSITORY}.git" repo
          echo "Testing commit: $(git -C repo log -1 --format='%h %s')"
          [ -f repo/tools/ci/run-all.sh ] || { echo "tools/ci/run-all.sh is missing: upload the latest zip first"; exit 1; }
      - name: Run all checks (the logic lives in the repository)
        env:
          SCOPE: ${{ github.event.inputs.scope }}
        run: bash repo/tools/ci/run-all.sh "${SCOPE:-all}"
      - name: Summary for the run page
        if: always()
        run: |
          [ -f repo/tools/ci/summary.sh ] && bash repo/tools/ci/summary.sh || echo "No summary script found"
```
