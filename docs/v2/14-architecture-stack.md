# Architecture and stack (proposal; freeze at Phase 1)

This **extends** `docs/architecture.md` (the earlier baseline stays). Versions and library names below are proposals; they must be verified by search at the Phase 1 stack freeze and recorded in `DECISIONS`.

## Layers

```
 UI layer         (one design language, per-form-factor layouts)
   |
 App services     pairing | policy | sessions | clipboard | transfer | media | input | audit | health | updater
   |
 Shared core      protocol | crypto | identity | transport | discovery | scheduler | storage
   |
 Platform adapters  capture | input injection | audio | camera | secure storage | notifications | service/background | permissions
```

## Proposed stack

| Layer | Proposal | Why |
|---|---|---|
| Shared core | **Rust** | Memory-safe, fast, one codebase for all five desktop/mobile OSes, good QUIC/crypto crates |
| UI | **Flutter** for Android, iOS, Windows, macOS, Linux (alternative: Kotlin Multiplatform) | One UI codebase across the five targets |
| Adapters | Native per platform: Kotlin (Android), Swift (iOS/macOS), C#/Rust (Windows), Rust/C (Linux) | Capture, input and background services need deep OS access |
| TV / Wear | Small native UIs sharing the core | Different form factors |
| Protocol encoding | Schema-defined binary messages with strict validation and size limits | Fuzz-friendly, versioned |
| Build and release | Cloud CI on Linux, Windows and macOS runners; signed artifacts with checksums | The owner codes from a phone; Apple builds need macOS runners |

Rules from the process: memory-safe languages, strict linters, warnings as errors, lockfiles, dependency audit, static analysis, secret scanning; avoid C/C++ except isolated and fuzzed.

## Process model

| Platform | Processes |
|---|---|
| Windows host | UI agent (user session) + network engine + small privileged service (only for lock screen/UAC/secure attention) |
| macOS host | UI agent + engine; permissions granted via the OS prompts |
| Linux host | UI + engine + portal/PipeWire helper; systemd user service |
| Android | One app with a foreground service; helper path for debugging-based control is separate and opt-in |
| iOS | App plus broadcast extension for screen sharing |

## Core data model

| Entity | Key fields |
|---|---|
| Device | id, name, type, public key, capability manifest, roles |
| Network | id, root public key, members, revocation counter |
| Pairing | pair id, device pair, pair key reference, state (active, suspended, revoked), created, last used |
| Invite | invite id, hash of secret, expiry, scope, state |
| CapabilityGrant | pair, capability, scope, expires, granted by, state |
| AppPolicy | pair, app id, state (hidden, view, control, ask) |
| Session | id, initiator, target, grants snapshot, streams, path, limits |
| Stream | id, class, codec/params, stats |
| Transfer | id, manifest hash, chunk map, state |
| ClipboardItem | id, type, size, ttl, sensitive flag, pinned |
| AuditEvent | time, actor, action, result, previous-hash |
| HealthFinding | check id, severity, advice, state |

## Protocol skeleton (extends the baseline in `docs/architecture.md`)

- Every message carries: protocol version, session id, message id, type, counter, timestamp, payload (as in the baseline).
- Capability negotiation first; unknown capabilities are refused, not guessed.
- Separate stream classes (file 13); control streams are tiny and authenticated.
- Strict validation: unknown fields rejected, sizes capped, malformed input closes the stream.
- The authorization check happens in the **receiving** device for every action, using its own policy store.

## Folder boundaries (extends `BLUEPRINT.md` section 25)

New reserved folders (README-only for now): `ios/`, `tv/`, `wear/`, `web/` (only if decision D-07 approves), and under `shared/`: `protocol/`, `permissions/`, `policy/`, `transfer/`, `clipboard/`, `media/`, `input/`, `discovery/`, `identity/`, `audit/`, `health/`, `updater/`, `models/`. Existing `android/`, `host/*`, `shared/networking`, `shared/security`, `shared/session` stay.

## UI direction

The UI must be **original**, not a clone of any remote-desktop or phone-link product. Design DNA is created at Phase 4 and checked with a distinctness test. Principles already fixed by the owner: toolbox is a thin line until needed; keyboard is an overlay; everything important reachable in one tap; clear indicators; Gujarati/Hindi/English first.

## Licence and legal notes for dependencies

The repository is proprietary. Use permissive-licensed libraries (MIT, BSD, Apache-2.0). Avoid GPL/AGPL code in the shipped product. Codec patent and licence terms (H.264, H.265) and trademark checks for the name need a legal review (decision D-11).
