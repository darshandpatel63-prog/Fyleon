# Study report (existing apps and verified facts)

**Research status:** a short verification search was done on 2026-10-17 for the facts that most change the plan. The comparison of existing apps below is **from general knowledge and is unverified**. It must be re-checked with live research in Phase 1 before design and feature decisions are frozen. No ratings, review quotes or statistics are used here on purpose.

## 1. Verified facts (searched 2026-10-17)

| Fact | Sources (paraphrased) | Plan effect |
|---|---|---|
| Android 17 Advanced Protection Mode stops apps that are not genuine accessibility tools from using the Accessibility API, and revokes existing grants while it is on | Security press reports and Android Authority coverage of Android 17 Beta 2, March 2026 | Accessibility cannot be the only way to control an Android phone (files 02, 07) |
| Google's developer verification for installing apps on certified Android devices: registration opened in March 2026, enforcement starts on 2026-09-30 in Brazil, Indonesia, Singapore and Thailand, and is planned worldwide in 2027; a limited account type for small hobby distribution was announced | Android Authority timeline article of 2026-06-18; security press | Register as a developer early; decide Play vs direct APK (D-06) |
| scrcpy supports virtual displays, audio forwarding on Android 11+, camera mirroring on Android 12+, and virtual keyboard/gamepad input over USB or TCP/IP debugging | scrcpy repository and release notes | Technique reference for the Android helper path (file 07); it is Apache-2.0 licensed, so reuse needs a licence review (D-11) |

## 2. Apps to study in Phase 1 (general knowledge, unverified)

| App or feature | What it is known for | Keep | Fix or do differently |
|---|---|---|---|
| AnyDesk / TeamViewer | Cross-platform remote desktop with ID-based access | Easy remote access, file transfer, session UI | ID-based entry is a favourite scam path; we use single-use invitations instead |
| Chrome Remote Desktop | Simple remote access to a computer | Simplicity | Needs an account and cloud; we need none |
| RustDesk | Open-source remote desktop with self-hosted relay | Self-hosted relay idea fits R1 | Ours adds per-app policy and the device network |
| Parsec / Moonlight with Sunshine | Very low-latency streaming | Encoder and pacing techniques | Add security-first pairing and permissions |
| scrcpy | Android mirroring and control by debugging | Helper path, virtual display, camera and audio forwarding | Needs a PC and cable/pairing; we add a network-native UI |
| KDE Connect / GSConnect | Clipboard, notifications, file sharing, remote input | Feature set and trust model | GPL code must not be copied; we write our own |
| Microsoft Phone Link | Phone and PC integration | Notification mirroring, apps on PC (on some devices) | Works only in certain combinations; we are device-agnostic |
| Samsung DeX / Flow, Motorola Smart Connect / Ready For | Phone desktop modes on big screens | Desktop-style windows | Control is tied to the phone; we accept keyboard, mouse and any device |
| Apple Continuity, Universal Control | Seamless device handoff, shared keyboard/mouse | The feel we want | Apple-only; we are cross-platform |
| Google Quick Share / LocalSend | Fast nearby file sending | Simple UX, local speed | Add permissions, integrity, history, mesh |
| Syncthing | Peer-to-peer sync without cloud | Trust model, no central server | Different goal; borrow ideas for folder sync (E25) |
| Tailscale-style mesh networks | Secure device mesh | Key-based identity | They use a coordination server; we keep rendezvous optional |
| Synergy / Barrier / Input Leap | Software KVM across computers | Cursor crossing edges | Extend to phones/tablets/TVs where possible |
| Presentation remotes | Phone as clicker | Simple controls | Part of the toolbox |

## 3. Study tasks for Phase 1

| ID | Task |
|---|---|
| P1.S.1 | Verify each app above with current sources (features, permissions, data practices, store policy history) |
| P1.S.2 | Collect common user complaints in paraphrased form (lag, disconnects, ads, subscriptions, scams, battery) |
| P1.S.3 | Check the current state of OS APIs listed as *unverified* in files 02, 04, 07, 08, 10 |
| P1.S.4 | Confirm minimum OS versions and store rules |
| P1.S.5 | Run the design distinctness test once Design DNA exists |
