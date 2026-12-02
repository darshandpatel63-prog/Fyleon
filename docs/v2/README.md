# RemoteLinkDesk v2 plan — index

**Plan date:** 2026-10-17  
**Repository mode:** still **documentation-only** (no code, no build, no installer).  
**Status of every feature in these files:** `Planned` (see status vocabulary in `../../BLUEPRINT.md` section 36).  
**Project tier:** 3 (it controls real devices, files, camera, microphone and clipboard). Security has veto power over every other decision.

## What v2 is

v2 **extends** the existing blueprint. Nothing from `BLUEPRINT.md`, `docs/architecture.md`, `docs/development.md` or the folder READMEs was removed. If a v2 file ever disagrees with the safety rules in `BLUEPRINT.md` sections 18-20 and 35 (no stealth, explicit consent, least privilege, no custom crypto), **the safer rule wins**.

v2 adds: a universal device family, a personal device network (many-to-many), per-pair QR/link lifecycle, per-app visibility policy, two display modes, a full keyboard / touchpad / air-mouse and a hide-away toolbox, a multi-device clipboard, fast transfer, camera / microphone / speaker / cast, a no-owned-server model, a self-checking security engine, and a long list of extras.

## Reading order

| # | File | What it answers |
|---|---|---|
| 00 | [Owner brief (verbatim)](00-owner-brief-original.md) | The owner's exact words |
| 01 | [Locked requirements F1-F30](01-requirements-locked.md) | What must be built, and where it is planned |
| 02 | [Device support matrix](02-device-support-matrix.md) | Which device can do what, honestly |
| 03 | [Device network and topology](03-device-network-and-topology.md) | Many devices connected to many devices |
| 04 | [Connectivity: offline, online, radios](04-connectivity-offline-online.md) | Wi-Fi, Bluetooth, internet, no owned server |
| 05 | [Pairing, QR and link lifecycle](05-pairing-qr-link-lifecycle.md) | Per-device QR/link, rotation, revocation |
| 06 | [Permissions, app policy, access control](06-permissions-app-policy-access.md) | Who may connect, what apps are visible |
| 07 | [Display modes and desktop mode](07-display-modes-desktop-mode.md) | Mobile view vs full desktop view |
| 08 | [Input, keyboard, mouse, toolbox](08-input-keyboard-mouse-toolbox.md) | Full keyboard, touchpad, air mouse, side toolbox |
| 09 | [Clipboard and file transfer](09-clipboard-and-file-transfer.md) | Clipboard history, fast and safe transfer |
| 10 | [Camera, mic, speaker, cast, recording](10-media-camera-mic-speaker-cast.md) | Media sharing between devices |
| 11 | [Extras added](11-extras-added.md) | New features proposed and added directly |
| 12 | [Security, privacy, threat model](12-security-privacy-threat-model.md) | Priority number one |
| 13 | [Performance, background, reliability](13-performance-background-reliability.md) | "No lag" turned into measurable targets |
| 14 | [Architecture and stack](14-architecture-stack.md) | Modules, process model, data model |
| 15 | [Roadmap and acceptance gates](15-roadmap-acceptance-gates.md) | Phase order, first vertical slice |
| 16 | [Decisions, risks, honest limits](16-decisions-risks-limits.md) | What the owner must decide; what is impossible |
| 17 | [Study report](17-study-report.md) | Existing apps studied, verified facts |
| 18 | [Gujarati summary](18-gujarati-summary.md) | Short summary in Gujarati |
| 19 | [Data map, permissions, key register](19-data-map-permissions-keys.md) | Planned privacy and permission inventories |

## Change log

| Date | Change | Requested by |
|---|---|---|
| 2026-10-17 | v2 plan created (files 00-19); BLUEPRINT section 40+, README, development and architecture notes extended; nothing removed | Owner |

## Gate status (from the app-builder process)

| Gate | Meaning | Status |
|---|---|---|
| A | Features, platforms, design direction, crew, blueprint skeleton approved | **Waiting for owner review** |
| B | Security Controller approves, blueprint frozen | Not started |
| C | Per-slice acceptance | Not started |
| D | Release verification | Not started |

No implementation starts until the owner approves Gate A and answers the open questions in file 16.

## Round 2 pointer (2026-10-18)

Round 2 requirements and amendments are in [../v3/README.md](../v3/README.md). Where v3 changes a v2 rule, v3 says so explicitly (see `../v3/14-privacy-security-amendments.md`); the safety rules stay.
