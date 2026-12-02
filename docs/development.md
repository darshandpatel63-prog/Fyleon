# Development status and next milestones

## Current status — 2026-10-17

The current `main` branch is intentionally **Markdown-only**. Implementation code, tests, package manifests, build configuration, CI workflows, and non-Markdown license files have been removed at the owner's direction. Earlier commits may contain historical implementation, but it is not present in the current working tree.

## What this means

- There is no buildable or installable application in the current branch.
- No automated test command or CI workflow is available in the current branch.
- Product features described in `../BLUEPRINT.md` are planned requirements, not completed features.
- The former protocol and pairing implementation must not be assumed to exist in the current branch.
- Do not report successful builds, tests, platform support, or releases without new evidence.

## Next task

Review `../BLUEPRINT.md` and `architecture.md` for consistency. When the owner explicitly authorizes implementation, restore the minimum project scaffold for Phase 1, implement and test the versioned protocol foundation, document verification results, and then proceed phase by phase.

## Implementation status vocabulary

Use the status labels defined in `../BLUEPRINT.md`: Planned, In progress, Implemented, unverified, Verified, OS-limited, and Blocked. Record test environment and evidence for any feature described as verified.

## v2 plan status — 2026-10-17

The v2 planning documents were added under `v2/` (see `v2/README.md`). The repository is still **Markdown-only** and cannot build or install anything.

Next steps, in order:

1. Owner reads `v2/18-gujarati-summary.md` and answers the questions in `v2/16-decisions-risks-limits.md`.
2. Owner approves Gate A.
3. On the owner's explicit START, implementation begins with Phase 1 and vertical slice 1 from `v2/15-roadmap-acceptance-gates.md` (Windows host to Android viewer on one LAN: pair, view, revoke). *This is only the **first test slice**, chosen because an Android phone is the only device the owner can test with today. It is not a product limit: every other system follows in the roadmap (see `v3/22-all-systems-parity-plan.md`).*

Every v2 feature carries the status **Planned** until evidence says otherwise.

## v3 plan status — 2026-10-18

Round 2 documents are in `v3/`. The only automation allowed for now is `.github/workflows/apply-zip-update.yml` (delivered separately; text in `v3/12-apply-zip-workflow.md`). Builds, artifacts and other workflows wait until the owner's Actions storage is cleared (`v3/11`). Premium stays OFF. Start from `../HANDOVER.md`.

## Round 3 note — 2026-10-18

Free-only rule and release packaging are in `v3/20` and `v3/19`. Still exactly one workflow; the build workflows are specified there but not added.

## Implementation started — 2026-10-18

Phase 1 task 1 is in the repository. Run the rule checks with `cd tools/reference-model && python3 -m unittest -v test_model test_network_model test_health_model test_transfer_model test_clipboard_model test_premium_model`, and the language files with `cd tools/l10n-check && python3 check.py`. Compile and run the Rust tests with `cargo test --workspace` when a Rust toolchain is available (CI later). See `v3/23-implementation-status.md`.
