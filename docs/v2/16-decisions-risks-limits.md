# Decisions, risks and honest limits

## A. Decisions the owner must make

Each has a **recommended default** so work can continue if the owner prefers to say "use your default".

| ID | Decision | Options | Recommended default |
|---|---|---|---|
| D-01 | Stack | Rust core + Flutter UI, or Kotlin Multiplatform, or fully native | Rust core + Flutter UI + native adapters |
| D-02 | First platforms to build | Order of Android, Windows, macOS, Linux, iOS | Android + Windows first (vertical slice 1), then macOS, Linux, iOS |
| D-03 | Rendezvous and relay model (no owned server) | R1 self-hosted, R2 home hub, R3 project stateless relay, R4 third-party | R2 + R1, with R3 optional and off by default |
| D-04 | When does a QR/link become invalid | Strict (any drop), default (explicit disconnect/revoke/suspicion), loose | Default; strict mode as a setting |
| D-05 | Android high-risk permissions (Tier C): Accessibility, notification access, all-files access, query-all-packages | Add / add only for specific features / avoid | Avoid where a safer path exists; Accessibility only as an explained opt-in; all-files access only after owner approval |
| D-06 | Android distribution | Google Play, direct APK, both | Both; register as a developer now because verification is being phased in (file 02) |
| D-07 | Browser client for TVs and guests | Yes / no | No until Phase 15; it adds a web surface |
| D-08 | Minimum OS versions | To be set from current adoption | Decide at Phase 1 after a search |
| D-09 | Cast baseline | Own cast protocol, plus optional standards interop | Own protocol first |
| D-10 | Post-quantum hybrid key exchange | Now / later / no | Later, when audited libraries exist |
| D-11 | Legal review | Name/trademark, codec licences, dependency licences | Do before Phase 18 |
| D-12 | Privacy law scope | India DPDP, GDPR, others | Check before release |
| D-13 | Gate A | Approve this plan | Owner to approve after reading file 18 |

## B. Open questions for the owner (maximum ten)

1. Which devices do you actually own for testing (phones, tablets, PCs, Mac, TV, watch, iPhone)?
2. Is iPhone/iPad support required for version 1, knowing an iPhone can control others but **cannot be controlled** from outside?
3. Should the app be published on Google Play, or only sent as a file (APK), or both?
4. Are you willing to run one small always-on helper (an old PC, a Raspberry Pi, or a cheap server) for internet access when direct connection fails?
5. For remote control of an Android phone, are you comfortable with a one-time "wireless debugging" setup for the best result?
6. Who are the first users: only you and family, or the public?
7. Languages for the first version: Gujarati, Hindi, English?
8. Should "Privacy screen" and "Browser client" (both Owner gate) stay in the plan?
9. Do you accept that "per-app control" is best-effort on some systems?
10. Should unattended access be limited to your own devices, or can friends be allowed?

## C. Things that are not possible (or not honest to promise)

| Wish | Reality | What we do instead |
|---|---|---|
| Zero lag | Network and encoding always add delay | Targets, adaptive quality, graceful degradation |
| Unhackable | No such software exists | Defence in depth, health checks, honest residual risk list |
| Control an iPhone remotely | iOS gives no public way | View-limited sharing; iPhone as controller |
| Control any Android phone with no setup | Needs capture consent plus a control path; Android 17 restricts Accessibility | Tiered paths with plain explanations |
| Silently switch Wi-Fi/Bluetooth on | Modern OS versions require the user | One-tap prompt |
| Bypass lock screen, UAC or passwords | Must never be bypassed | User unlocks; service helps with secure prompts where allowed |
| Standard Miracast between any phone and any PC | Most phones cannot be receivers; apps lack system rights | Own cast protocol + system cast UI where available |
| Works with no helper behind strict carrier NAT | Both ends hidden | Relay or hub; if disabled, honest "no path" |
| Perfect per-app hiding | System dialogs and pop-ups can escape | Window-scoped capture, safe blank, "best effort" label |
| Hidden remote access | Forbidden by the blueprint | Always visible indicator |
| Background camera/mic on iOS | Not allowed | Foreground use; document |
| Phone microphone/camera as PC webcam/mic without drivers | OS virtual devices need signing/extensions | Later phase per OS |

## D. Risk register

| ID | Risk | Likelihood | Impact | Mitigation | Owner role |
|---|---|---|---|---|---|
| R-01 | Android control paths restricted further by new Android versions | High | High | Multiple paths, helper path, honest UI | Android Engineer |
| R-02 | Store policy rejection of remote-control app | Medium | High | Visible indicators, explicit consent, no stealth, policy review before submission | Orchestrator |
| R-03 | Scope too large | High | High | Vertical slices, strict phase gates, extras by priority | Orchestrator |
| R-04 | Carrier NAT blocks direct connection | High | Medium | Hub/relay options, IPv6, honest messages | Networking Engineer |
| R-05 | Hardware encoder limits on PCs | Medium | Medium | Shared encode, software fallback | Desktop Engineer |
| R-06 | Wayland/compositor differences on Linux | High | Medium | Portal paths, documented matrix | Desktop Engineer |
| R-07 | Driver signing for virtual camera/display | High | Medium | Defer to later phases | Desktop Engineer |
| R-08 | Misuse by scammers | Medium | High | No public IDs, scam warnings, anti-prompt-bombing | Security Controller |
| R-09 | Key loss locks the owner out | Medium | Medium | Clear re-pairing, optional encrypted export | Security Controller |
| R-10 | No real devices to test | Medium | High | Blocker list; mark "built, untested" honestly | Quality Controller |
| R-11 | Battery drain from background services | Medium | Medium | Adaptive modes, batching, user control | Android Engineer |
| R-12 | Dependency or build compromise | Low-Medium | High | Supply-chain controls (file 12) | Security Controller |
| R-13 | Legal/licence issues (codecs, trademark) | Medium | Medium | Legal review before release | Orchestrator |
| R-14 | Owner time limited | High | Medium | START/CONTINUE model from `BLUEPRINT.md` section 29 | Orchestrator |

## E. Decision log

| Date | Decision | Evidence |
|---|---|---|
| 2026-10-17 | Keep documentation-only mode; add v2 plan as Markdown | Owner brief |
| 2026-10-17 | Add extras directly (list in file 11), with four Owner gates (E5, E6, E35, E36) | Owner brief |
| 2026-10-17 | No public connection IDs | Scam resistance, file 05 |
| 2026-10-17 | Android control uses several paths, not Accessibility alone | Verified Android 17 change, file 02 |
