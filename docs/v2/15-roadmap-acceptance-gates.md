# Roadmap and acceptance gates (v2)

This **extends** the phases in `BLUEPRINT.md` sections 26 and 37. The old phases stay as history; v2 reorders and enlarges them for the new scope. Security foundations always come before showy features.

No dates are given because team size and devices on hand are unknown. Effort: S, M, L, XL.

## Task ID format

`P<phase>.<sub>.<task>` as in the process template. Owner roles: Orchestrator, Security Controller (veto), Quality Controller, Android Engineer, Desktop/Platform Engineer, Networking Engineer, UI/UX Designer.

## Phases

| Phase | Name | Main deliverables | Size | Replaces/extends old phase |
|---|---|---|---|---|
| 0 | Plan and decisions | v2 documents (this folder), answers to file 16 questions, threat model baseline | done / waiting for owner | Phase 0 |
| 1 | Foundation | Stack freeze, protocol, crypto, identity, storage, CI skeleton, security regression harness | L | Phases 1-2 start |
| 2 | Pairing and revocation | QR/link/code, per-pair keys, tombstones, revocation, rate limits, guest pairing design | M | Phase 2 |
| 3 | Permissions and policy engine | L1/L2/L3 policy, prompts, audit log, presets, disconnect/panic | L | Phase 3, 11 |
| 4 | Local discovery and transport | mDNS and BLE private discovery, QUIC-style transport, reconnect, manual connect, stats | L | Phase 4 |
| 5 | **Vertical slice 1** | Windows host to Android viewer on one LAN: pair, view-only screen, revoke, disconnect, indicator | L | Phase 5 |
| 6 | Input and toolbox shell | Touch/pointer, full keyboard, touchpad, air mouse, side toolbox, overlay rules | XL | Phases 6, 5 |
| 7 | Clipboard | Per-peer clipboard, history, paste-on-device | M | Phase 9 |
| 8 | File transfer | Chunked, resumable, verified, Received area, remote browser, Turbo transfer | L | Phase 8 |
| 9 | macOS and Linux hosts | Capture, input, permissions, X11/Wayland paths | XL | Phase 5 follow-on |
| 10 | Internet connectivity | NAT traversal, relay, rendezvous options, unattended access, Wake Proxy | XL | Phases 6-7 |
| 11 | Android as host | Mirror, control paths (helper, accessibility decision), Bluetooth HID | XL | Phase 11 |
| 12 | Mesh and multitasking | Personal Device Network, hub mode, session graph, scheduler, device manager | XL | Phase 12 |
| 13 | Media | Audio, speaker, remote camera, microphone, cast, recording, background services | XL | Phases 13-14 |
| 14 | Desktop mode and displays | Phone desktop mode (Tier B), extended displays, TV UI, multi-view | XL | New |
| 15 | More clients | iPhone/iPad, Android TV, Wear OS, (watchOS, tvOS, web per decisions) | XL | New |
| 16 | Extras | By priority from file 11 | XL | New |
| 17 | Hardening | Performance targets, soak/chaos, external security review, bug bounty prep | L | Phase 14 |
| 18 | Release | Signing, packaging, store submissions, update channel, rollback, checksums, support matrix | L | Phase 15 |

## Vertical slice 1 (first thing to build once authorized)

Goal: prove the hardest pieces in the smallest end-to-end path.

| Item | Detail |
|---|---|
| Devices | One Windows PC, one Android phone, same Wi-Fi |
| Flow | Phone shows QR; PC scans or types code; both confirm verification string; PC grants "view screen"; phone views the desktop; owner revokes; phone is disconnected and old QR is dead |
| Must work | Reconnect after Wi-Fi blip, indicator on PC, immediate disconnect, audit log entry, denied request when not granted |
| Not yet | Input, files, clipboard, internet |
| Security gate | T-01, T-02, T-03, T-04, T-08 pass |
| Evidence | Documented test run with device and OS versions |

## Gates (from the app-builder process)

| Gate | When | Passes when |
|---|---|---|
| A | Before Phase 1 | Owner approves features, platforms, decisions, design direction, crew |
| B | End of Phase 1 plan | Security Controller approves threat model, data map, key register, update plan; blueprint frozen |
| C | After every slice | Acceptance criteria met on every target platform tested; platforms not tested are marked "built, untested" |
| D | Before release | Scans, regression, recovery drill, update/rollback test, permission audit, release checklist |

## Acceptance gate summary per phase

| Phase | Gate (short) |
|---|---|
| 1 | Invalid, oversize, replayed and unauthenticated messages fail closed |
| 2 | Bad, expired, reused or unapproved pairing never creates trust; revoking one pair leaves others |
| 3 | Not-granted or revoked capability always rejected; disconnect effective within about one second |
| 4 | Paired devices connect on LAN; unauthorized peers cannot act; discovery leaks nothing useful |
| 5 | A real desktop is viewable on Android for a long session without corruption or unauthorized capture |
| 6 | Input maps correctly across zoom, rotation, resolution; full keyboard and both mouse styles work; toolbox never covers the app unasked |
| 7 | Clipboard off by default; stops after revoke; sensitive items never synced |
| 8 | Corrupted, interrupted, duplicated, unauthorized transfers handled; no partial file shown complete |
| 10 | Direct and relay paths authenticate; relay cannot read data; no-path case reported honestly |
| 11 | Every Android capability has a documented permission path and tested denial |
| 12 | Concurrent sessions remain isolated; closing one never corrupts another |
| 13 | Every media feature: indicator, consent, stop within about one second |
| 14 | Tier B desktop mode controllable by keyboard/mouse on tested devices; unsupported devices explain why |
| 17 | Targets in file 13 met or shortfalls documented; soak and chaos suites pass |
| 18 | Clean build, signed artifacts, install/upgrade/rollback tested, release checklist passes |

## What the owner must supply before code starts (blockers)

Answers to file 16 questions; developer accounts and signing certificates (Google Play and/or direct APK registration, Apple Developer, Windows signing); a list of real test devices (Android phones and tablets, Windows PC, Mac, Linux PC, a TV, an iPhone if iOS is in scope); a decision on where the CI runs.
