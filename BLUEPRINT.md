# RemoteLinkDesk — Project Blueprint

## 1. Official Project Identity

**Project:** RemoteLinkDesk  
**Official repository:** https://github.com/darshandpatel63-prog/RemoteLinkDesk  
**Official repository owner:** darshandpatel63-prog

This blueprint is the authoritative product and development plan for RemoteLinkDesk.

All source code, documentation, workflows, tests, build configuration, and future implementation work for this project must remain in the official repository above.

A collaborator may develop using their own GitHub account, but collaborator authentication does not change repository ownership.

---

## 2. Vision

RemoteLinkDesk is a privacy-first device-to-device remote control and connectivity platform.

The core idea is:

> A user's phone can remotely use their own laptop/desktop, while the laptop/desktop can also remotely use the phone. Multiple computers, laptops, phones, tablets, and other supported devices should be able to connect together and participate in multitasking sessions.

> **All-devices clarification (owner, 2026-10-18):** "phone" and "laptop" are only **examples**. The product is for **every type of system and device** (Android, iOS/iPadOS, Windows, macOS, Linux, ChromeOS, smart TVs, watches, tablets, small boards such as Raspberry Pi and others), in **any direction**, and every feature must say what each system can really do (see `docs/v2/02` and `docs/v3/22`).

The actual operating system and applications remain on the device where they are installed. RemoteLinkDesk provides the secure connection, display, input, file transfer, device controls, and session management.

---

## 3. Core Use Cases

> *Reading note:* the next two use cases are written with an Android phone and a computer as the **example pair**. The same model applies to any device pair (for example tablet to TV, laptop to laptop, iPhone to Windows PC, TV to Linux PC), limited only by what each operating system allows.

### Computer → Android

From an Android phone, the user can remotely open and use the complete computer desktop.

The user should be able to operate actual applications installed on the computer, including examples such as:

- Excel
- Paint
- Browsers
- Terminals
- VS Code
- Antigravity
- Codex
- Claude Code
- Unreal Engine
- Development tools
- File managers
- Other installed applications

The phone does not need to install those desktop applications.

### Android → Computer

The computer should also be able to securely view/use supported phone functionality through RemoteLinkDesk.

Depending on Android security restrictions and user permissions, this can include:

- Phone screen viewing
- Phone input/control where Android permits it
- File browsing
- Wireless file transfer
- Mobile-to-computer clipboard
- Device information
- Other explicitly permitted capabilities

RemoteLinkDesk must clearly distinguish features that Android permits from features that require special Android permissions or cannot be provided by the OS.

---

## 4. Bidirectional Remote Model

RemoteLinkDesk is intended to support both directions:

**Phone → Computer**

and

**Computer → Phone**

The architecture should not be designed as a permanently one-way remote-desktop product.

> **All-devices clarification:** the two directions above are examples. Any supported device can be controller, host, display or input endpoint toward any other supported device.

Each device has a role that can be dynamically selected:

- Controller
- Remote display
- File-transfer endpoint
- Input endpoint
- Host
- Client
- Or multiple roles at the same time

---

## 5. Multi-Device Networking

RemoteLinkDesk should support more than two devices.

Example:

- Android phone
- Windows laptop
- Windows desktop
- MacBook
- Linux PC
- Android tablet
- Another supported mobile device

These devices should be able to connect internally and participate in multitasking where technically supported.

Example:

Phone A controls Computer A.

At the same time:

Phone A transfers a file to Computer B.

Computer A displays Phone A.

Computer B can remain connected to Computer A.

The architecture should support multiple simultaneous sessions while enforcing per-device permissions.

> **All-devices clarification:** the device list above is an example, not a limit. Smart TVs, smart watches, ChromeOS devices, iPhones/iPads, small Linux boards and other supported devices take part in the same network, with per-device limits documented in `docs/v2/02` and `docs/v3/22`.

---

## 6. Connection Types

### A. Same Local Network

If devices are connected to the same Wi-Fi/LAN:

Device A
↓
Local network
↓
Device B

Internet access should not be required.

Prefer direct local communication.

### B. Different Networks / Different Locations

The devices must also work when they are connected to completely different networks.

Example:

Computer:
Home Wi-Fi

Phone:
College Wi-Fi

The user should still be able to connect.

Another example:

Computer:
Home broadband

Phone:
Mobile data

The connection should still work.

The system should prefer:

1. Direct peer-to-peer connection where possible.
2. NAT traversal.
3. Secure relay fallback when direct connectivity is impossible.

The user should not normally need manual router port forwarding.

### C. No Communication Network

If two devices are in different places and neither has any network path to the other, remote communication is physically impossible.

The application must report this honestly.

---

## 7. Pairing

Every device-to-device relationship must require explicit first-time authorization.

Support either or both:

- QR-code pairing
- Short one-time pairing code

Suggested flow:

1. Device A selects “Add Device”.
2. Device A displays QR/code.
3. Device B scans/enters it.
4. Both devices display the device identity.
5. Both sides ask for first-time permission.
6. Secure keys/identity are established.
7. The devices become paired.

A paired device can later be revoked.

---

## 8. First-Time Permissions

Every capability must require first-time explicit permission from the relevant device.

Examples:

- Screen sharing
- Remote control
- Keyboard input
- Mouse/touch input
- File transfer
- Clipboard
- Terminal
- Phone control
- Device information
- Audio
- Camera/microphone where ever supported and explicitly requested

Permissions must be:

- Clearly explained
- Explicitly approved
- Stored securely
- Individually revocable
- Switchable from settings

The user must be able to disable a permission later without deleting the whole pairing.

A permission being granted once must not silently grant unrelated future capabilities.

---

## 9. Permission Management

Create a per-device permission screen.

Example:

### My Android Phone

Remote screen:
ON

Remote control:
ON

File transfer:
ON

Clipboard:
ON

Audio:
OFF

Terminal:
N/A

[Disable all permissions]

The same concept applies to computers and other supported devices.

---

## 10. Remote Desktop Requirements

When the computer is opened on the phone:

- Desktop should fit correctly.
- Applications must remain inside the remote desktop session.
- Touch input must map correctly to mouse/input.
- Windows must remain correctly composited.
- Remote applications must not visually overlap incorrectly.
- The Android UI must not accidentally cover or corrupt the remote application.
- Floating controls should hide when not needed.
- Zoom and pan must not break input coordinates.

Support:

- Full screen
- Fit-to-screen
- Actual resolution
- Zoom
- Pan
- Mouse pointer
- Left click
- Right click
- Double click
- Drag
- Scroll
- Keyboard
- Special keys

---

## 11. No Overlap / Stable Rendering Requirement

This is a critical product requirement.

When a remote computer is displayed on the phone:

> RemoteLinkDesk must behave as a stable remote desktop surface.

Do not allow unrelated Android applications, overlays, controls, dialogs, or RemoteLinkDesk UI elements to unintentionally overlap the remote computer session.

The remote desktop must have a predictable rendering boundary.

Floating controls must be deliberately placed and must not block the user's active application.

The system must handle:

- Orientation changes
- Different screen ratios
- Different computer resolutions
- Notches
- Navigation bars
- Android gesture areas
- Keyboard appearance
- Zoom
- Full-screen transitions

The application must avoid crashes and rendering corruption during normal supported operation.

---

## 12. Application Independence

A core requirement is that the user should not need to leave RemoteLinkDesk merely to access a remote computer.

The remote desktop session should remain inside RemoteLinkDesk.

The user should be able to open and operate remote:

- Apps
- Websites
- Files
- Terminals
- Development environments
- Other desktop windows

without RemoteLinkDesk unnecessarily launching external Android applications.

If an Android OS restriction makes a feature impossible to keep entirely inside the app, document the limitation rather than pretending it is supported.

---

## 13. Multitasking

RemoteLinkDesk must be designed for simultaneous device usage.

Examples:

- Computer A remote session remains open.
- Computer B transfers a file.
- Phone receives a notification.
- Tablet is connected to Computer A.
- Computer A is connected to Computer B.

Where technically practical, users should be able to manage multiple sessions without disconnecting existing sessions.

Provide a session/device manager.

Example:

### Active Devices

Phone
● Connected

Home PC
● Connected

College Laptop
● Connected

Tablet
● Connected

Allow the user to switch between sessions.

---

## 14. Wireless File Transfer

RemoteLinkDesk must provide fast wireless file transfer.

Support:

- Phone → computer
- Computer → phone
- Computer → computer
- Phone → phone where supported
- Tablet ↔ computer
- Other paired-device transfers where supported

Requirements:

- Direct LAN transfer when devices are on the same network
- P2P transfer where practical
- Secure relay fallback when necessary
- Encryption in transit
- Progress indicator
- Pause/resume where practical
- Large-file support
- Multiple-file transfer
- Folder transfer where practical
- Transfer history
- Cancellation
- Integrity verification

Optimize for high transfer speed.

Do not unnecessarily route local transfers through a cloud server.

---

## 15. Clipboard

Support secure bidirectional clipboard synchronization where permitted.

Examples:

Phone → computer  
Computer → phone  
Computer A → computer B

Make clipboard synchronization individually configurable.

Do not silently store clipboard contents centrally.

---

## 16. Terminal

When controlling a computer, provide terminal access.

Windows:

- PowerShell
- Command Prompt
- Windows Terminal where practical

macOS/Linux:

- Shell/Terminal

Terminal commands execute on the remote computer.

Do not execute remote computer commands on the Android device accidentally.

---

## 17. Remote Storage

Provide secure access to the remote device's permitted storage.

Support:

- Browse
- Search where practical
- Upload
- Download
- Rename
- Copy
- Move
- Create folder
- Delete with confirmation
- File metadata

Respect operating-system permissions.

Never expose unrestricted storage without authorization.

---

## 18. Security Model

RemoteLinkDesk controls real devices and therefore security is a primary requirement.

Implement:

- Secure device identity
- Explicit pairing
- Encrypted communication
- Secure key storage
- Short-lived pairing codes
- Session authentication
- Device revocation
- Permission revocation
- Rate limiting
- Brute-force protection
- Replay protection
- Session termination
- Connection logs
- Host-visible active-session status

Use mature cryptographic libraries/protocols.

Do not invent custom cryptography.

---

## 19. Privacy

RemoteLinkDesk should be privacy-first.

Do not unnecessarily store:

- Screen frames
- Personal files
- Clipboard data
- Terminal history
- Application content
- Personal documents

on central servers.

When a relay is required, prefer an encrypted transport relay rather than a storage service.

Document exactly what data can leave a device.

No unnecessary advertising SDKs.

No unnecessary analytics.

No unnecessary tracking.

---

## 20. Host Visibility

Remote sessions must never be stealthy.

The computer owner should see when another device is connected.

Example:

**RemoteLinkDesk — Android Phone Connected**

Provide an immediate disconnect option.

Never implement:

- Hidden remote access
- Stealth mode
- Authentication bypass
- Security bypass
- Hidden persistence
- Unauthorized device access

---

## 21. Performance

Optimize for:

- Low latency
- Efficient screen encoding
- Adaptive frame rate
- Adaptive resolution
- Bandwidth detection
- Network quality detection
- Hardware acceleration where available
- Efficient input transport
- Android battery efficiency

Quality modes:

- Low
- Balanced
- High
- Maximum

Local LAN connections should prioritize speed and low latency.

---

## 22. Audio

Optional remote audio:

Computer → phone

and, where technically supported and explicitly authorized, other supported directions.

Audio must be independently permission-controlled.

---

## 23. Multi-Monitor

For computers with multiple monitors:

- Detect monitors
- Select monitor
- Switch monitor
- View multiple monitors where practical

---

## 24. Device Support

Priority:

1. Android client
2. Windows host
3. macOS host
4. Linux host

Architecture should remain extensible for:

- Android tablets
- Additional mobile devices
- Other desktop platforms
- Future supported devices

---

## 25. Suggested Architecture

RemoteLinkDesk should be a modular device-to-device system.

Suggested structure:

RemoteLinkDesk/

- android/
- host/
  - windows/
  - macos/
  - linux/
- shared/
  - protocol/
  - networking/
  - security/
  - permissions/
  - transfer/
  - clipboard/
  - session/
  - models/
- docs/
- scripts/
- .github/workflows/

The implementation may change this structure if a technically better design is justified.

---

## 26. Development Phases

### Phase 1
Repository and architecture.

### Phase 2
Device identity and secure pairing.

### Phase 3
LAN discovery and direct connection.

### Phase 4
Basic remote screen.

### Phase 5
Mouse/touch/keyboard control.

### Phase 6
Different-network internet connectivity.

### Phase 7
NAT traversal and secure relay fallback.

### Phase 8
File transfer.

### Phase 9
Clipboard.

### Phase 10
Terminal.

### Phase 11
Permission manager.

### Phase 12
Bidirectional mobile/desktop capabilities.

### Phase 13
Multi-device and multitasking.

### Phase 14
Multi-monitor and audio.

### Phase 15
Performance, reliability and crash hardening.

### Phase 16
Production packaging.

---

## 27. Testing Philosophy

Testing is required when it is useful or necessary.

Do not waste time creating meaningless tests for changes that do not need them.

For functional, networking, security, file-transfer, remote-control, build, and compatibility changes, perform appropriate automated or manual verification whenever possible.

Important test environments:

- Android + Windows same Wi-Fi
- Android + Windows different networks
- Android + macOS
- Android + Linux
- Phone + multiple computers
- Computer + multiple devices
- Large file transfer
- Network interruption
- Reconnection
- Permission revocation
- Invalid pairing
- Unauthorized connection
- Multiple simultaneous sessions
- Screen orientation changes
- Different resolutions
- Long-running sessions
- Application switching
- Crash/recovery behavior

Physical-device tests must be performed on real devices when emulation cannot reliably validate the feature.

---

## 28. GitHub Actions

Use GitHub Actions where appropriate for:

- CI
- Tests
- Builds
- Linting
- Static analysis
- Security checks
- Artifact generation
- Release validation

Avoid unnecessary workflows that consume excessive CI minutes.

Large/release builds may use workflow_dispatch.

---

## 29. Start / Continue Development Model

The human collaborator has limited time.

The normal human commands are only:

**START**

and

**CONTINUE**

### START

Inspect the repository and begin the next required task.

### CONTINUE

Inspect the current state and determine the next unfinished logical task from this blueprint and the existing implementation.

Do not ask the human what to do next unless a genuine human decision, credential, permission, physical-device action, certificate, or external approval is required.

After completing one task:

- implement
- verify when appropriate
- fix errors
- update documentation
- commit
- push to the official repository
- stop and wait for CONTINUE

Do not repeat completed work.

---

## 30. Official Repository Rule

All project work must remain in:

https://github.com/darshandpatel63-prog/RemoteLinkDesk

Before every push, verify the remote.

Expected:

https://github.com/darshandpatel63-prog/RemoteLinkDesk.git

Never create a duplicate project repository.

A collaborator may use their own GitHub account to contribute, but the official repository remains owned by:

**darshandpatel63-prog**

---

## 31. Reliability Requirements

RemoteLinkDesk must prioritize:

- No unnecessary crashes
- Stable rendering
- Stable connections
- Safe reconnect
- Correct input mapping
- Correct file-transfer integrity
- Permission enforcement
- Secure session termination
- Recovery from temporary network loss
- Long-running session stability

Do not call a feature complete merely because a UI exists.

A feature is complete only when its underlying functionality has been implemented and appropriately verified.

---

## 32. Known Technical Constraints

The product must be honest about OS limitations.

Android, Windows, macOS and Linux have different security and permission models.

Some capabilities may require:

- special OS permissions
- accessibility APIs
- screen-capture permission
- local network permission
- USB/debugging configuration
- platform-specific services
- signed applications
- administrator privileges

Implement the strongest supported functionality without bypassing OS security.

If something is technically impossible on a platform, document it clearly.

---

## 33. End Goal

The long-term RemoteLinkDesk experience should be:

**One secure device network for the user's own devices.**

A user should be able to connect:

Phone ↔ Laptop  
Phone ↔ Desktop  
Phone ↔ Tablet  
Laptop ↔ Desktop  
Laptop ↔ Phone  
Desktop ↔ Tablet  
and multiple supported devices together.

The devices should be able to:

- Remote-control each other where permitted
- View each other's screens where permitted
- Transfer files quickly
- Share clipboard where permitted
- Run simultaneous sessions
- Work on the same LAN without internet
- Work across different networks through secure connectivity
- Maintain individual permissions
- Disconnect/revoke access at any time

The final product should feel like a secure personal device network rather than merely a basic remote-desktop application.


---

## 34. Repository State and Documentation-Only Mode

**Current repository mode (2026-10-17): planning and documentation only.**

The repository is intentionally being reduced to Markdown planning documents. All non-Markdown files, including JavaScript source, tests, package manifests/lockfiles, build configuration, GitHub Actions workflow files, and the non-Markdown license file, are removed from the current branch at the user's direction.

Consequences must be explicit:

- The repository in this state is **not a buildable or installable application**.
- There is no runnable implementation, test command, CI workflow, APK, desktop installer, or release artifact in this documentation-only state.
- Existing implementation files are not silently assumed to still exist.
- The Git history may retain earlier commits, but the current working tree is documentation-only.
- Do not add source code or non-Markdown files again unless the user explicitly asks to begin implementation or restore build infrastructure.
- When implementation is authorized, use this blueprint as the requirements source and add the minimum necessary code, manifests, tests, workflows, and build files for the selected phase.

Markdown documents should remain only when they describe the product blueprint, architecture, development status, platform boundaries, security, networking, protocol, sessions, or the implementation plan. Folder-level README documents are acceptable when they preserve a clear future implementation boundary.

## 35. Product Principles and Non-Negotiable Requirements

1. **User-owned devices only:** connections require clear identity, explicit pairing, and visible active-session state.
2. **No stealth or security bypass:** never implement hidden remote access, persistence intended to evade detection, authentication bypass, or OS-permission bypass.
3. **Least privilege:** each capability is separately granted, explained, revocable, and denied by default.
4. **Privacy first:** prefer direct device-to-device data paths; do not centrally store screen contents, personal files, clipboard data, or terminal output unless a separately approved feature strictly requires it.
5. **Honest platform support:** distinguish implemented, planned, OS-restricted, and unsupported features. Never label a feature complete because a screen or placeholder exists.
6. **Local-first networking:** same-LAN operation should not require internet access. Cross-network operation may need signaling and/or an encrypted relay; no network path means no remote communication.
7. **Reliability:** safe disconnect, reconnect, interruption recovery, transfer integrity, session visibility, and permission revocation are acceptance criteria, not optional polish.
8. **No unnecessary service dependency:** avoid a mandatory central application server for same-LAN usage. Any relay or signaling service must be documented, minimized, and threat-modelled.
9. **No custom cryptography:** use mature, reviewed cryptographic protocols and libraries.
10. **User control:** users can see paired devices, active sessions, granted capabilities, and recent security-relevant events, and can revoke access immediately.

## 36. Implementation Status Vocabulary

Every feature in documentation, issues, release notes, and future UI must use one of these states:

- **Planned:** requirements are documented but no implementation exists.
- **In progress:** implementation has begun but acceptance criteria are not all met.
- **Implemented, unverified:** code exists but required testing has not passed.
- **Verified:** acceptance criteria have passed in a documented test environment.
- **OS-limited:** only a documented subset is possible because of platform restrictions.
- **Blocked:** a concrete dependency, approval, credential, or hardware test prevents progress.

Do not describe the whole product as implemented. In documentation-only mode, all product capabilities are planned unless there is explicit evidence of an implementation elsewhere.

## 37. Expanded Roadmap and Acceptance Gates

The phases below are sequential gates. Do not skip security foundations in order to demonstrate remote control sooner.

### Phase 0 — Documentation and decisions
- Keep this blueprint authoritative and keep platform notes aligned with it.
- Record architecture decisions, security assumptions, known limitations, and the exact next task.
- Confirm the intended minimum supported Android, Windows, macOS, and Linux versions before implementation.
- Define a threat model covering unauthorized pairing, stolen paired devices, malicious peers, replay, relay compromise, and local-network attackers.

**Gate:** scope, threat model, platform limits, and first vertical slice are documented.

### Phase 1 — Minimal repository and protocol foundation
- Restore only the required language/toolchain manifests and CI when implementation is authorized.
- Define versioned messages, strict schema validation, size limits, timestamps, unique message identifiers, and protocol-version negotiation.
- Reject malformed, unsupported, oversized, unauthenticated, expired, and unauthorized messages.
- Add focused tests for positive and negative protocol cases.

**Gate:** protocol tests pass and invalid input fails closed.

### Phase 2 — Device identity and pairing
- Establish stable per-installation device identities.
- Use short-lived, single-use pairing codes or QR pairing with clear device names and fingerprints.
- Require confirmation on both devices before trust is established.
- Protect private keys with platform-appropriate secure storage.
- Rate-limit attempts and expire pairing requests.
- Support device removal and credential/key rotation.

**Gate:** invalid, expired, replayed, or unapproved pairing cannot establish trust.

### Phase 3 — Capability permissions and session lifecycle
- Define a versioned capability registry for screen capture, input control, file transfer, clipboard, terminal, audio, and other separately approved functions.
- Apply deny-by-default permissions on every request, not only at pairing time.
- Support revoking one capability without removing the entire pairing.
- Provide host-visible active-session status and immediate disconnect.
- Make disconnect and revocation take effect promptly across active sessions.

**Gate:** an ungranted or revoked capability is consistently rejected.

### Phase 4 — Local discovery and secure LAN transport
- Discover peers on the local network without requiring internet access.
- Authenticate peers before accepting commands or sensitive data.
- Prefer direct transport and define connection timeout, retry, and reconnect behavior.
- Avoid exposing unnecessary listening ports or network metadata.
- Provide a manual connection path if automatic discovery is unavailable.

**Gate:** paired devices connect on the same LAN, and unauthorized peers cannot issue actions.

### Phase 5 — First desktop-to-Android remote screen
- Implement the Windows host first, followed by macOS and Linux.
- Request OS screen-capture consent through supported platform APIs.
- Stream frames efficiently with adaptive quality and backpressure.
- Keep the remote view within the app's rendering boundary.
- Handle rotation, resizing, scaling, notches, navigation bars, and keyboard appearance.

**Gate:** a real desktop is viewable on Android for a sustained session without corrupt rendering or unauthorized capture.

### Phase 6 — Input and remote desktop usability
- Map touch, pointer, keyboard, modifiers, special keys, scroll, drag, and coordinate scaling.
- Keep host consent and visible activity indicators active.
- Provide full-screen, fit-to-screen, zoom, pan, and monitor selection where supported.
- Prevent input from escaping to the wrong device or session.

**Gate:** input coordinates remain correct across resolution and orientation changes, and host disconnect stops control.

### Phase 7 — Cross-network connectivity
- Add connection negotiation and NAT traversal where feasible.
- Use an encrypted relay only when direct peer-to-peer transport fails.
- Do not require manual router port forwarding as the normal user flow.
- Document any signaling/relay service, availability assumptions, data exposure, and operating cost.
- Clearly report when no viable network path exists.

**Gate:** direct and relay paths authenticate peers, preserve end-to-end confidentiality where designed, and recover safely from network changes.

### Phase 8 — Secure file transfer and remote storage
- Support upload/download and paired-device transfers.
- Add chunking, integrity checks, progress, cancellation, and pause/resume where practical.
- Handle large files, multiple files, and folders where supported.
- Require explicit permission and confirmation for destructive remote file operations.
- Never treat a partially transferred file as complete.

**Gate:** corrupted, interrupted, cancelled, and unauthorized transfers are detected and handled safely.

### Phase 9 — Clipboard synchronization
- Implement optional, separately granted, bidirectional clipboard transfer.
- Avoid silent central clipboard storage.
- Provide clear status and disable controls.
- Respect platform clipboard restrictions and user consent.

**Gate:** clipboard transfer is disabled by default until granted and stops after revocation.

### Phase 10 — Terminal access
- Execute terminal commands only on the selected remote host.
- Show the target device and session clearly before commands are sent.
- Require a separate terminal capability, with a prominent warning and immediate stop/disconnect.
- Do not silently elevate privileges or bypass host OS controls.
- Treat command output as sensitive and avoid unnecessary persistence.

**Gate:** commands cannot be routed to the wrong device, and revoked terminal access is rejected.

### Phase 11 — Bidirectional Android capabilities
- Add Android screen sharing only through supported capture permission flows.
- Add phone input/control only where the OS permits it and the user has granted the necessary permissions.
- Clearly document capabilities that require accessibility, debugging, device-owner, or other special setup.
- Never promise unrestricted Android control on ordinary devices if the OS does not allow it.

**Gate:** every supported capability has a documented device/OS permission path and tested denial behavior.

### Phase 12 — Multi-device and multitasking
- Maintain a clear paired-device inventory and active-session manager.
- Support multiple simultaneous sessions within tested resource limits.
- Isolate permissions, streams, file transfers, and input routing per session.
- Add resource limits and fair scheduling to avoid one session starving others.

**Gate:** concurrent sessions remain isolated and disconnecting one session does not corrupt unrelated sessions.

### Phase 13 — Audio and multi-monitor
- Add monitor enumeration and monitor switching where supported.
- Add audio as an independent capability, disabled unless granted.
- Document platform-specific capture and routing limitations.

**Gate:** monitor selection and audio start/stop are reliable on supported test devices.

### Phase 14 — Security, performance, and recovery
- Run dependency and static security checks.
- Test rate limits, malformed messages, replay, reconnection, revocation, and session termination.
- Measure latency, frame rate, CPU, memory, battery use, and transfer throughput.
- Test network interruption, long-running sessions, and device sleep/wake.
- Fix crash and data-integrity issues before release claims.

**Gate:** documented security and reliability checks pass on real supported devices.

### Phase 15 — Release engineering
- Add platform-specific packaging and signing only when authorized.
- Protect signing keys and credentials; never commit secrets.
- Produce versioned release artifacts and checksums.
- Provide upgrade, rollback, uninstall, and data-removal guidance.
- Publish an accurate feature/support matrix and known limitations.

**Gate:** clean build, signed artifact, install/upgrade test, and release checklist pass.

## 38. Required Documentation for Each Future Feature

Before calling a feature verified, update the relevant Markdown documents with:

- Purpose and user-facing behavior.
- Supported platforms and minimum versions.
- Permission and consent flow.
- Data stored, transmitted, and retained.
- Threats and mitigations.
- Failure modes and recovery behavior.
- Acceptance criteria.
- Tests performed, device/OS versions, and results.
- Known limitations and remaining work.

## 39. Immediate Next Task

Because the current repository is documentation-only, the next task is **not** to claim a build or start a release. First review this blueprint and the remaining Markdown architecture notes for consistency. When the user explicitly authorizes implementation, restore the minimum project scaffold for Phase 1, implement one small vertical slice, test it, document the result, and only then proceed to the next phase.

Do not automatically restore deleted source code or workflows without that authorization.


---

## 40. v2 Expansion (added 2026-10-17)

The owner asked for the whole plan to be extended, keeping everything above. Nothing in sections 1-39 was removed or rewritten. The extension lives in [docs/v2/](docs/v2/README.md).

**Precedence rule:** if any v2 text conflicts with sections 18-20 or 35 (security, privacy, host visibility, product principles), the **safer rule wins** and the v2 text must be corrected.

### 40.1 Snapshot (process template)

| Item | Value |
|---|---|
| Purpose | One secure, private network of the owner's own devices: remote control, view, input, files, clipboard, camera, mic, speaker, cast |
| Platforms | Android, Windows, macOS, Linux (Tier 1); iOS/iPadOS, Android TV, ChromeOS, Wear OS (Tier 2); watchOS, tvOS, smart-TV web apps, browser client (Tier 3, decision D-07); see `docs/v2/02-device-support-matrix.md` |
| Tier | 3 (controls real devices, files, camera, microphone, clipboard) |
| Mode | Documentation-only (unchanged). Not buildable |
| Owner gate status | Gate A waiting for owner review |

### 40.2 Locked features F1-F30

Written in `docs/v2/01-requirements-locked.md`, derived from the owner's original words kept in `docs/v2/00-owner-brief-original.md`. They are mandatory. Extras are in `docs/v2/11-extras-added.md` (E1-E38, four with an Owner gate).

### 40.3 How v2 extends the earlier sections

| Earlier section | Extended by |
|---|---|
| 3-5 Use cases, bidirectional model, multi-device | `docs/v2/02`, `03` (Personal Device Network, hub, session graph) |
| 6 Connection types | `docs/v2/04` (connection ladder, radios, no owned server, rendezvous options) |
| 7-9 Pairing, permissions | `docs/v2/05` (per-pair QR/link lifecycle), `06` (three-layer policy, per-app visibility) |
| 10-12 Remote desktop, stable rendering | `docs/v2/07` (four view modes, desktop mode, overlay rules) |
| 13-17 Multitasking, transfer, clipboard, terminal, storage | `docs/v2/03`, `09`, `13` |
| 18-20 Security, privacy, host visibility | `docs/v2/12` (threat register T-01..T-30, Security Health Check, data map) |
| 21-23 Performance, audio, multi-monitor | `docs/v2/13`, `10`, `07` |
| 24-25 Device support, architecture | `docs/v2/02`, `14` |
| 26 and 37 Phases and gates | `docs/v2/15` (reordered roadmap, vertical slice 1) |
| 27 Testing | `docs/v2/13` (soak, chaos, concurrency, rendering, transfer tests) |
| 32 Known constraints | `docs/v2/16` (honest limits) and verified findings in `docs/v2/17` |

### 40.4 Process hardening topics (answered in v2)

| Topic | Where |
|---|---|
| Privacy and data classification | `docs/v2/12` section 8, `19` section 1 |
| Disaster recovery | `docs/v2/12` section 9 |
| Supply chain | `docs/v2/12` section 9 |
| Key lifecycle | `docs/v2/12` section 9, `19` section 3 |
| Secure updates and rollback | `docs/v2/12` section 9 |
| Abuse and fraud | `docs/v2/05`, `12` section 9 |
| Security regression | `docs/v2/12` section 10 |

### 40.5 Updated immediate next task

Replaces nothing in section 39; adds to it. The next task is still **not** to build. It is: the owner reads `docs/v2/18-gujarati-summary.md`, answers the questions in `docs/v2/16-decisions-risks-limits.md`, and approves Gate A. Only then does implementation start with Phase 1 and vertical slice 1 (`docs/v2/15-roadmap-acceptance-gates.md`).

### 40.6 Change log

| Date | Change | Reason | Requested by |
|---|---|---|---|
| 2026-10-17 | Added section 40 and `docs/v2/` (21 Markdown files) | Owner requested a full plan update covering all devices, mesh, QR lifecycle, app policy, display modes, input, clipboard, media, security and extras | Owner |


---

## 41. v3 Expansion (added 2026-10-18)

The owner sent a second round of requirements. Nothing above was removed. The extension lives in [docs/v3/](docs/v3/README.md); the hand-off for new chats is [HANDOVER.md](HANDOVER.md).

**Owner amendments** (see `docs/v3/14-privacy-security-amendments.md`): ads on phones and tablets (AdMob), Firebase accounts and billing records, Razorpay payments, aggregated owner counters. These replace only the words "no unnecessary advertising SDKs", "no unnecessary analytics" and "no data on any server" in section 19; the **safety core is unchanged**: session data never reaches those services, no stealth, deny by default, no custom crypto.

| New area | Where |
|---|---|
| Auto-reconnect, Away/Paused/Disconnected states, select-and-disconnect, nicknames, signed device profile, permission templates | `docs/v3/02` |
| 3D "keycap" design system, Orbit Dial menu, animations, themes | `docs/v3/03` |
| Onboarding | `docs/v3/04` |
| Plans (Free, Premium, Premium+, Ultra Premium+), OFF switch | `docs/v3/05` |
| AdMob placements and rules | `docs/v3/06` |
| Accounts, Razorpay, payment history, entitlements | `docs/v3/07` |
| Four-layer premium lock | `docs/v3/08` |
| Owner control centre | `docs/v3/09` |
| Game controller | `docs/v3/10` |
| Languages, GitHub-Actions-only build, storage rules | `docs/v3/11` |
| The one workflow | `docs/v3/12` |
| Name, licence, protection | `docs/v3/13`, `LICENSE.md` |
| Developer info | `docs/v3/15` |
| Phases 7b, 19, 20 and decisions D-13..D-25 | `docs/v3/16` |

Section 28 (GitHub Actions) is refined: **only one workflow** exists for now; artifacts must not be uploaded until the storage problem is solved.

| Date | Change | Requested by |
|---|---|---|
| 2026-10-18 | Added section 41, `docs/v3/` (20 files), `HANDOVER.md`, `LICENSE.md` | Owner |


---

## 42. Round 3 decisions (added 2026-10-18)

Owner answers recorded in `docs/v3/README.md` (round 3 section): repository **private**; whole system on **free services** (Firebase Spark, Cloudflare Workers Free for the small server part, no card); product name stays **RemoteLinkDesk**; Android output is **`.aab` plus `.apk`**; every system is released as **one zip with `direct/` and `store/` folders**. See `docs/v3/19-release-packaging-formats.md` and `docs/v3/20-free-only-operating-plan.md`.

| Date | Change | Requested by |
|---|---|---|
| 2026-10-18 | Added section 42; v3 files 19 and 20 | Owner |


---

## 43. Round 4 decisions (added 2026-10-18)

Owner answers recorded in `docs/v3/README.md` (round 4 section): Android uses the **owner's own signing key**; a **public releases-only repository** is used with pre-release labels; **coding is paused** while the plan is finished. New design: **one device profile per signed-in device, subscription on the account, same-account devices auto-link with zero permissions after approval by an existing device**, device limits **5 / 11 / 18 / unlimited** (`docs/v3/21`), and a more generous Free plan (`docs/v3/05`, Round 4 matrix). Section 29 (START/CONTINUE) applies again only when the owner asks for code.

| Date | Change | Requested by |
|---|---|---|
| 2026-10-18 | Added section 43; `docs/v3/21` | Owner |


---

## 44. Round 5 decisions (added 2026-10-18)

The owner confirmed auto-link, approval of new devices and the meaning of the device limit; the 100-device ceiling can be raised by an Ultra Premium+ user with explicit permission; and the product is for **every system and device type**, with equivalents for each (`docs/v3/22`). Coding remains paused.

| Date | Change | Requested by |
|---|---|---|
| 2026-10-18 | Added section 44; `docs/v3/22` | Owner |


---

## 45. Round 6 decisions (added 2026-10-18)

Firebase holds only **accounts, premium plan and expiry, payment records, the owner's plan catalogue and counters computed from them**; **no device data**. Device rosters and membership certificates live on the devices. Ultra Premium+ is shown as **"25+ (Unlimited)"**; permission is asked on the user's own devices at the **101st** device and cannot be changed from Firebase. Sections 2-5 gained all-devices clarifications. Coding starts only after the owner applies the delivered zip and says Start.

| Date | Change | Requested by |
|---|---|---|
| 2026-10-18 | Added section 45; Round 6 sections in `docs/v3/21`, `07`, `09`, `14`, `20`, `22` | Owner |


---

## 46. Implementation started (2026-10-18)

The owner applied the plan and wrote **Start**. Implementation begins with Phase 1, task 1: the shared core rules (`shared/protocol`, `shared/permissions`, `shared/identity`), verified by an executable reference model in `tools/reference-model`. Evidence and the honest status ("Built, untested" for Rust, "Tested (rules only)" for the model) are in `docs/v3/23-implementation-status.md`. Only one workflow still exists; a `ci-check` workflow is proposed (decision D-35). Per section 29, work stops here and waits for **CONTINUE**.

| Date | Change | Requested by |
|---|---|---|
| 2026-10-18 | Added section 46; Cargo workspace; three Rust crates; reference model | Owner (Start) |


---

## 47. Phase 1 task 2 (2026-10-18)

Added `shared/network`: device roster kept on the devices, join approval by a signed membership certificate, plan limits (Free 5, Premium 11, Premium+ 18, Ultra unlimited shown as "25+ (Unlimited)"), the Ultra permission step at the 101st device on the user's own device, downgrade pausing, auto-link with zero permissions, join-request rate limiting and lazy live-link planning. Rules verified in `tools/reference-model` (32 of 32 tests pass); the Rust code is built but not yet compiled (`docs/v3/23-implementation-status.md`). Per section 29 work stops and waits for **CONTINUE**; decision D-35 (a manual `ci-check` workflow) is still open.

| Date | Change | Requested by |
|---|---|---|
| 2026-10-18 | Added section 47; `shared/network`; second reference-model file | Owner (Start) |


---

## 48. Phase 1 task 3 (2026-10-18)

Added `shared/health`: the Security Health Check decision engine (findings, score, level, recommended actions, run schedule). It judges facts supplied by platform adapters and never touches the OS, a clock or the network. Rules verified in `tools/reference-model` (43 of 43 tests pass); the Rust is built but not compiled. Per section 29 work stops and waits for **CONTINUE**; decision D-35 (manual `ci-check` workflow) is still open and is now the main blocker for compiling anything.

| Date | Change | Requested by |
|---|---|---|
| 2026-10-18 | Added section 48; `shared/health`; third reference-model file | Owner (Start) |


---

## 49. Phase 1 task 4 (2026-10-18)

Added `shared/transfer`: the safety rules of file transfer as pure logic (name and path sanitising, executable and archive risk, manifest limits, resume chunk map, completion only with all chunks and a matching hash, decompression-ratio and free-space checks). Verified in `tools/reference-model` (52 of 52 tests pass); the Rust is built but not compiled. Work stops and waits for **CONTINUE**; decision D-35 (manual `ci-check` workflow) is still open and is the main blocker for compiling any of the Rust.

| Date | Change | Requested by |
|---|---|---|
| 2026-10-18 | Added section 49; `shared/transfer`; fourth reference-model file | Owner (Start) |


---

## 50. Phase 1 task 5 (2026-10-18)

Added `shared/clipboard`: the clipboard manager rules as pure logic (last copy, history with a TTL clamped to the plan, pins, sensitive items masked and never shared, per-peer modes, shared or separate clipboards, size limits that become file transfers, no echo loops, wipe on revoke). Verified in `tools/reference-model` (63 of 63 tests pass); the Rust is built but not compiled. Work stops and waits for **CONTINUE**; decision D-35 (manual `ci-check` workflow) is still open and is the main blocker.

| Date | Change | Requested by |
|---|---|---|
| 2026-10-18 | Added section 50; `shared/clipboard`; fifth reference-model file | Owner (Start) |


---

## 51. Phase 1 task 6 (2026-10-18)

Added `shared/premium`: plan limits as data (the Round 4 matrix), the premium master switch (OFF means everyone is on Free), lease validity (device-bound, time window, offline grace, clock-rewind protection) and the four-layer vault state machine. No cryptography, no server. Verified in `tools/reference-model` (74 of 74 tests pass); the Rust is built but not compiled. Work stops and waits for **CONTINUE**; decision D-35 is still the main blocker for compiling.

| Date | Change | Requested by |
|---|---|---|
| 2026-10-18 | Added section 51; `shared/premium`; sixth reference-model file | Owner (Start) |


---

## 52. Phase 1 task 7 (2026-10-18)

Added `shared/l10n` (Gujarati, Hindi, English interface text, 66 entries) and `tools/l10n-check` (structure checker, 6 tests). The wording was written by the AI assistant and needs the owner's review. The optional manual-only `ci-check.yml` was prepared for the owner but is **not** part of the repository (decision D-35 still open). Work stops and waits for **CONTINUE**.

| Date | Change | Requested by |
|---|---|---|
| 2026-10-18 | Added section 52; `shared/l10n`; `tools/l10n-check` | Owner (Start) |


---

## 53. First real CI run (2026-10-21)

The owner added the manual `ci-check` workflow (decision D-35 approved) and ran it. All eight Rust crates compiled; one test-only arithmetic underflow in `shared/health` stopped the run before any test executed. It was fixed, `rustfmt.toml` was added, and `ci-check` version 2 was delivered. From now on **no further Rust is written before the previous code compiles and its tests run in CI**. Rule: two workflows exist (`apply-zip-update.yml`, `ci-check.yml`); still no artifacts or caches.

| Date | Change | Requested by |
|---|---|---|
| 2026-10-21 | Added section 53; fixed the health test; `rustfmt.toml`; `ci-check` v2 | Owner |


---

## 54. Phase 1 task 8: crypto glue (2026-10-21)

Added `shared/crypto`: SHA-256 for the hashing trait, Ed25519 identity and verifier, and a Noise XX secure channel with a signed identity binding and replay protection, all through audited libraries (`sha2`, `ed25519-dalek`, `snow`). The owner reported the previous build green in `ci-check`. This is the first crate with outside dependencies and has **not** been compiled yet; per the rule adopted in section 53, work stops until the owner runs `ci-check` and reports the result. Decision D-36 (Noise XX) is proposed; risks R-36 (no lockfile) and R-37 (needs external review) were added.

| Date | Change | Requested by |
|---|---|---|
| 2026-10-21 | Added section 54; `shared/crypto` | Owner (Start) |


---

## 55. CI evidence (2026-10-22)

The owner's screenshot shows `ci-check #3` green (22 s, commit 901709a). Eight crates are now recorded as **Tested in CI**. Whether `shared/crypto` was included is unconfirmed (the run was probably too short to include its outside libraries), so it stays **Built, untested**. `ci-check` version 3 prints the commit and each crate's result on the run page and pins Ubuntu 24.04. No new Rust code was added in this step.

| Date | Change | Requested by |
|---|---|---|
| 2026-10-22 | Added section 55; crate statuses updated; `ci-check` v3 | Owner (screenshot) |


---

## 56. Universal ci-check (2026-10-22)

The manual `ci-check` workflow is now a fixed "door"; its logic is in `tools/ci/run-all.sh` and `summary.sh`, which discover Python tests, checker scripts and the Rust workspace by themselves and are updated by the normal zip. The owner replaces the workflow file one last time. Rule: new checks go into `tools/ci/run-all.sh`, never into the workflow. No new Rust was written in this step; `shared/crypto` is still unconfirmed in CI.

| Date | Change | Requested by |
|---|---|---|
| 2026-10-22 | Added section 56; `tools/ci/`; `docs/v3/24` | Owner |


---

## 57. Icons, app shell and test builds (2026-10-24)

`ci-check #4` showed all nine Rust crates passing. This round added: icons for every system generated from the owner's artwork (only the "R + chain" mark; platform logos in the art are not used), a Flutter app shell with an animated splash screen ("Powered by D.D. Tech Labs"), 3D keycap buttons and three languages, a manual `build.yml` workflow that builds test apps and commits them straight to `releases/<system>/` on `main` (no artifacts), a QR-secret pairing handshake in `shared/crypto` and lockfile help in CI. Everything new is **Built, untested** until `ci-check` and `build` have run. Warning recorded: committed binaries grow the repository (D-37).

| Date | Change | Requested by |
|---|---|---|
| 2026-10-24 | Added section 57; `app/`, `assets/icons/`, `tools/build/`, `tools/icons/`; docs 25 and 26 | Owner |
