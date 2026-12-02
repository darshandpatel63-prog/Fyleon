# tools/ci

The logic of `ci-check`. The workflow file `.github/workflows/ci-check.yml` is only a
"door": it clones the repository and runs `run-all.sh`, then `summary.sh`. Because this
logic lives **in the repository**, it is updated by the normal zip and the workflow file
never has to be edited again (unless something very different is needed, such as secrets
or artifacts).

What `run-all.sh` finds by itself: Python tests (`tools/**/test_*.py`), checker scripts
(`tools/*/check.py`), the Rust workspace (`Cargo.toml`), and notes for Flutter or Gradle
projects until their steps are added here.

Run locally: `bash tools/ci/run-all.sh python` (needs Python 3).

## Update 2026-11-18

The "Rust crates" block of the Summary now also shows the message of every panic (the line after "panicked at"), so a failing test explains itself without opening the log.
