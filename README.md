# RemoteLinkDesk

Privacy-first device-to-device remote access, control, and fast wireless file transfer.

> **For every type of device and system** (owner clarification, 2026-10-18): phones, tablets, laptops, desktops, smart TVs, smart watches, and other devices on Android, iOS/iPadOS, Windows, macOS, Linux, ChromeOS and more. Examples in older documents that mention only a phone and a laptop are **examples**, not limits. See [docs/v3/22-all-systems-parity-plan.md](docs/v3/22-all-systems-parity-plan.md).

## Official repository

https://github.com/darshandpatel63-prog/RemoteLinkDesk

## Project plan

The authoritative product requirements, security principles, architecture direction, phased roadmap, acceptance gates, and implementation rules are in [BLUEPRINT.md](BLUEPRINT.md).

Supporting Markdown notes:

- [Architecture baseline](docs/architecture.md)
- [Development status and next steps](docs/development.md)
- [Android boundary](android/README.md)
- [Windows host boundary](host/windows/README.md)
- [macOS host boundary](host/macos/README.md)
- [Linux host boundary](host/linux/README.md)
- [Networking direction](shared/networking/README.md)
- [Security direction](shared/security/README.md)
- [Session direction](shared/session/README.md)
- Other systems: [iOS](ios/README.md), [TV](tv/README.md), [Watch](wear/README.md), [Browser client (only if approved)](web/README.md)

## Current repository mode

As of 2026-10-17, this repository is intentionally **documentation-only**. Non-Markdown files, including implementation code, tests, package manifests, build files, workflows, and the non-Markdown license file, have been removed at the owner's direction.

**This repository state cannot build or install an application.** No source implementation, automated tests, CI workflow, APK, desktop installer, or release artifact is present in the current tree. The project capabilities described in the blueprint are requirements and plans, not claims of completed functionality.

Do not restore code or non-Markdown files until implementation is explicitly authorized. When that happens, use the blueprint as the source of truth and restore only the files required for the selected phase.

## Safety and privacy

RemoteLinkDesk is intended for the user's own devices and must never bypass operating-system security, hide active remote access, or permit unauthorized control. Pairing must be explicit, capabilities independently permissioned, and active sessions visible with immediate disconnect.

The repository is currently licensed/documented as proprietary and all-rights-reserved in the project plan. Do not treat public GitHub visibility as permission to reuse the software.

## v2 plan (added 2026-10-17)

The project plan was extended without removing anything above. Start with the index: [docs/v2/README.md](docs/v2/README.md).

Quick links:

- [Owner brief, verbatim](docs/v2/00-owner-brief-original.md)
- [Locked requirements F1-F30](docs/v2/01-requirements-locked.md)
- [Security, privacy and threat model](docs/v2/12-security-privacy-threat-model.md)
- [Roadmap and gates](docs/v2/15-roadmap-acceptance-gates.md)
- [Decisions, risks and honest limits](docs/v2/16-decisions-risks-limits.md)
- [Gujarati summary](docs/v2/18-gujarati-summary.md)

The repository is still documentation-only: it cannot build or install an application, and every v2 feature is **Planned**.

## v3 plan (added 2026-10-18)

Round 2 of the plan is in [docs/v3/README.md](docs/v3/README.md). A new chat should start with [HANDOVER.md](HANDOVER.md). Licence: [LICENSE.md](LICENSE.md) (proprietary, all rights reserved).

## Implementation status (2026-10-18)

The owner wrote **Start**. The repository is no longer documentation-only: Phase 1 tasks 1 to 7 added a Cargo workspace (`shared/protocol`, `shared/permissions`, `shared/identity`, `shared/network`, `shared/health`, `shared/transfer`, `shared/clipboard`, `shared/premium`) and three-language text (`shared/l10n`) and a Python reference model (`tools/reference-model`). Rust is **built but not yet compiled** (no toolchain in the assistant environment). Details: [docs/v3/23-implementation-status.md](docs/v3/23-implementation-status.md).
