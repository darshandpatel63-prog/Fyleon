# Roadmap, decisions and risks (v3)

Extends [../v2/15](../v2/15-roadmap-acceptance-gates.md). The v2 phase numbers stay; v3 inserts or enlarges phases.

## 1. Phase changes

| Phase | Change from v3 |
|---|---|
| 1 Foundation | Add: brand decision, repository visibility decision, **CI skeleton with the single zip-apply workflow only**, secrets policy, design tokens file |
| 2 Pairing and revocation | Add: auto-reconnect rules, Away/Paused/Disconnected/Blocked states ([02](02-connection-lifecycle-nicknames-templates.md)) |
| 3 Permissions and policy | Add: nicknames, signed device profile, permission templates with inherit/override, select-and-disconnect, Disconnect all |
| 4 Local discovery and transport | Add: Design DNA freeze and distinctness test; 3D design system base ([03](03-ui-ux-3d-design-system.md)) |
| 6 Input and toolbox | Add: Orbit Dial, themes, animation set; onboarding screens ([04](04-onboarding-setup-flow.md)) |
| **7b (new) Game controller** | Controller-only and remote-play modes, layout editor, mapping fallback, dead-man release ([10](10-game-controller.md)) |
| 17 Hardening | Add: Firestore rules tests, ad placement tests, lock attack tests |
| **19 (new) Accounts, billing, ads, premium** | Firebase Auth with email verification, Firestore rules, App Check, server component, Razorpay (and Play Billing/IAP per decision), plans from Firestore, payment history, AdMob wrapper with six formats, consent, lease signer, four-layer vault, owner Admin screen, FCM, Remote Config. **All behind `premium_enabled=false` and ad switches** until the "app complete" gate |
| **20 (new) Switch-on gate** | Owner reviews completeness, runs the security and billing regression, sets `premium_enabled=true` and ad flags |
| 18 Release | Add: store listings, privacy policy update, account-deletion page, `app-ads` file, trademark filing, licence check |

Why accounts/premium come late: the owner wants the app **complete first**, with premium OFF until then ([05](05-plans-and-feature-split.md)). The code is written in Phase 19 but the switch stays off until Phase 20.

## 2. First CI work (inside Phase 1)

1. Owner uploads the repo zip and the single workflow (handover steps).
2. After the monthly storage problem is solved by **deleting artifacts** (see [11](11-stack-languages-github-actions.md)), add `ci-check` first (cheap, no artifacts), then `build-android`.
3. Add the other workflows only when the owner says so.

## 3. Decisions for the owner (v3)

Each has a recommended default.

| ID | Decision | Options | Recommended default |
|---|---|---|---|
| D-13 | Repository visibility | Private / public | **Private** (copy protection; accept 2,000 free minutes) |
| D-14 | Payment provider per store | Razorpay only / Play Billing + Razorpay for non-Play / user choice billing | Provider interface; Play Billing on Google Play, Razorpay on direct APK and desktop, IAP on iOS; check India rules at release |
| D-15 | Server component host | Firebase Blaze with budget alert / free serverless host | Blaze with a very low budget alert, if the owner can add a card; else the free host |
| D-16 | Premium unlock mode on new device | Lease renews while signed in / one-time until plan end with timer | Renewing lease (24 h) |
| D-17 | Analytics | Counters only / add Google Analytics for Firebase | Counters only |
| D-18 | Windows virtual gamepad | Own signed driver / mapping fallback only | Mapping fallback first, driver later |
| D-19 | Plan names and prices | Owner | Names as given, prices set from console |
| D-20 | Lifetime plan | Yes / no | No at launch |
| D-21 | Age rating and audience | General / 13+ / 18+ | Not for children |
| D-22 | Legal owner name and court city for the licence | Owner | Needed before release |
| D-23 | Brand name | Setuvyom / other | Setuvyom after trademark search |
| D-24 | TV ads | Skip / evaluate later | Skip |
| D-25 | House promotions on desktop | Yes / no | Yes, small, owner-controlled |

(D-01 to D-12 are in [../v2/16](../v2/16-decisions-risks-limits.md) and stay open.)

## 4. Honest limits (v3 additions)

| Wish | Reality | What we do |
|---|---|---|
| Ads on every device | AdMob supports Android and iOS only | Ads on phones/tablets; house promos elsewhere |
| Razorpay for all unlocks | Play and Apple have billing rules | Provider interface; per-store choice |
| Everything on the Firebase free tier | Spark cannot run server code; Blaze needs a billing account | Decision D-15; free quotas still apply |
| Unbreakable lock | Impossible on user-controlled devices | Server leases, hardware keys, short life, peer checks, bans |
| Fingerprint **and** iris specifically | OS exposes "strong biometric" only | Two separate hardware-key prompts; PIN fallback |
| GitHub storage resets next month | Minutes reset, storage does not | Delete artifacts; storage-safe CI rules |
| Licence stops copying of the idea | Law protects expression, not ideas | Private repo plus licence plus trademark plus secrecy |
| Test on all devices | Only one Android phone exists | Rust tests in CI; others "built, untested" |
| Games with anti-cheat | May block virtual input | Warnings; no cheating features |
| Phone Desktop Mode like vendor features | Needs a one-time setup on Android | Tier B helper, honest UI |

## 5. Risk register additions

| ID | Risk | L | I | Mitigation |
|---|---|---|---|---|
| R-15 | Public repo exposes design | Medium | High | Make private now (D-13) |
| R-16 | Store rejects payment method | Medium | High | Provider interface (D-14) |
| R-17 | Owner Firebase account compromised | Low | Very high | 2FA, backup codes, second admin, audit |
| R-18 | Free-tier limits exceeded | Medium | Medium | Caching, counters, quota monitor; Spark shuts a product off at quota |
| R-19 | Actions storage blocks all builds | High now | High | Delete artifacts, retention 1 day, zero spending limit |
| R-20 | Ad SDK policy strike | Medium | High | Placement rules, test matrix, consent |
| R-21 | Name collision | Medium | Medium | Trademark search before launch |
| R-22 | Lock bypass published | Medium | High | Short leases, rotation, peer checks, bans |
| R-23 | Scope explosion | High | High | Premium late, extras by priority, vertical slices |
| R-24 | Game controller misuse in online games | Medium | Medium | No cheat features, warnings |
| R-25 | Workflow zip abuse | Low | High | Branch protection, 2FA, path checks |

## 6. Open questions to the owner (round 2)

1. Make the repo **private** now? (Strongly recommended.)
2. Can you add a card to Firebase for the Blaze plan (free within quota, with a budget alert), or should we use a free serverless host?
3. Approve **Setuvyom** as the product name after you do the trademark search?
4. Legal owner name, city and contact email for the licence?
5. Distribution: Google Play, direct APK, or both? (It decides the payment provider.)
6. Which prices and plan names for launch? (You can set them later in the console.)

## Round 3 update (2026-10-18): decision log

| ID | Decision | Result |
|---|---|---|
| D-13 | Repository visibility | **Private** (owner) |
| D-15 | Server part | **No Blaze, no card.** Firebase Spark plus Cloudflare Workers Free ([20](20-free-only-operating-plan.md)) |
| D-23 | Brand name | **Keep RemoteLinkDesk** (owner). Setuvyom dropped |
| D-06 | Android distribution | **Google Play with `.aab`** plus direct **`.apk`**, both always built ([19](19-release-packaging-formats.md)) |
| D-26 (new) | Android signing key | Open. Recommended: give Play our own app signing key so Play and direct APKs share one signature |
| D-27 (new) | Public downloads | Open. Recommended: a separate public releases-only repository |
| D-14 | Payment provider per store | Open; Windows Store allows its own commerce, so Razorpay is fine there |

Risks added: **R-26** free tiers change limits or terms (mitigation: caching, fail-safe leases, owner cost-watch list); **R-27** Google Play personal-account rule (12 testers for 14 days) delays the first Play release (mitigation: direct APK first, or an organisation account); **R-28** Apple costs money, so Apple targets wait; **R-29** Workers CPU cap of 10 ms per request (mitigation: Ed25519, token caching).

Phase note: the packaging layout in [19](19-release-packaging-formats.md) is a **Phase 1 requirement** (the first build workflow must already output it), and the free-only rules in [20](20-free-only-operating-plan.md) apply to every phase.

## Round 4 update (2026-10-18): decision log

| ID | Decision | Result |
|---|---|---|
| D-26 | Android signing key | **Own key** (owner: "potani"). Give Play our own app signing key at the first upload; keep two offline backups; never lose or leak it |
| D-27 | Public downloads | **Public releases-only repository**, created early. Public releases are allowed even while testing is incomplete, so each one is labelled **pre-release** with a tested-status list ([19](19-release-packaging-formats.md)) |
| D-28..D-31 | Auto-link, approval, ceiling, limit meaning | Proposed defaults in [21](21-account-device-profiles-auto-link-limits.md); owner to confirm |
| G47 | Coding is **paused** | Plan first. The Phase 1 draft of the protocol crate was withdrawn and is not in the repo |

New risks: **R-30** account takeover linking attacker devices (approval flow, certificates); **R-31** free tier too generous for revenue or too poor for adoption (all numbers are remote-tunable); **R-32** "unlimited" devices strain free-tier writes (daily coarse updates, ceiling 100).

## Round 5 update (2026-10-18): decision log

| ID | Decision | Result |
|---|---|---|
| D-28, D-29, D-31 | Auto-link on, approval required, limit counts devices in one network | **Confirmed** by the owner |
| D-30 | Ceiling | 100 default, **user can raise** it on Ultra Premium+ with permission, absolute cap 1000 |
| D-32, D-33 | Watches counting, Apple login rule | Open (recommended defaults in [22](22-all-systems-parity-plan.md)) |

New risk **R-33**: Firebase has no official SDK for Linux and only partial support for Windows (verified 2026-10-18); mitigation: call Firebase's public REST interfaces from the Rust core and verify in Phase 1.

## Round 6 update (2026-10-18): decision log

| ID | Decision | Result |
|---|---|---|
| D-30 | Ultra ceiling | Default 100; permission asked at the 101st device on the user's own device; **no Firebase field**; shown as "25+ (Unlimited)" |
| D-34 (new) | Optional hashed seat counter on the server | Open; default **no** (owner wants only accounts and premium in Firebase) |
| Firebase scope | Accounts, plan, expiry, payments, owner catalogue, premium counters only | **Decided by the owner** |
| Start rule | Coding starts only after the owner applies the zip and says Start | **Decided by the owner** |

Risk **R-34**: with no cloud directory, automatic linking across the internet needs a hub or one QR (mitigation: documented honestly, LAN auto-link works, QR always works). Risk **R-35**: account sharing by strangers cannot be detected without a server count (mitigation: optional D-34, short leases).

## Round 7 update (2026-10-21): decision log

| ID | Decision | Result |
|---|---|---|
| D-35 | Allow a manual `ci-check` workflow | **Approved by the owner** (added and run). Version 2 delivered. Now two workflows exist: `apply-zip-update.yml` and `ci-check.yml`; no artifacts, no cache, no other workflow |

First run found one test-only compile error (fixed); see `23-implementation-status.md` section 6.

Round 9 (2026-10-24): D-37 **committing binaries to `main` makes the repository grow** (about 15 to 60 MB per build); owner chose it for simplicity; switch to Releases or a single-commit `releases` branch after roughly 15 to 30 builds. Risk **R-38**: nobody has compiled the Flutter app yet.

Universal ci-check (2026-10-22): the workflow is a fixed door and `tools/ci/*.sh` holds the logic; see `24-ci-check-universal.md`.

| ID | Decision | Result |
|---|---|---|
| D-36 | Session handshake | **Noise XX** (`Noise_XX_25519_ChaChaPoly_BLAKE2s`) through the `snow` library, with a signed Ed25519 identity binding (proposed by the planner in Phase 1 stack freeze; owner may object) |

Risk **R-36**: dependencies are not locked (no `Cargo.lock` committed), so builds may change when libraries update. Mitigation: commit `Cargo.lock` after the first successful dependency build (needs a small CI step or a manual copy). Risk **R-37**: the Noise-plus-binding composition is our own protocol design and needs an external review.


## Round 7 (2026-10-29)

| ID | Decision | Result |
|---|---|---|
| D-38 | Phone control path for G56/G57 | **Open.** Proposed: debugging helper first, Accessibility only if the owner approves **D-05**; see `27` |
| D-39 | Start with window mode | **Proposed**; cross-edge shared input later |
| D-40 | No APK or other builds until the full release app for all devices; `build.yml` deleted by the owner | **Decided by the owner (2026-10-29).** Two workflows remain: `apply-zip-update.yml` and `ci-check.yml`. `tools/build/` scripts and `releases/` stay as history; a copy of the workflow text is kept in `docs/v3/archive-build-workflow.yml.txt` (inert text, not a workflow) |

Risk **R-39**: a game or banking app may block or detect injected input, or the control path may be too slow for fast games. Risk **R-40**: some online games forbid input tools. Risk **R-41** (found 2026-10-29): the last Windows test build made an **empty zip** (22 bytes) because `tools/build/build.sh` picks the first folder named `Release`; fix before any future Windows build (take `runner/Release`, fail on an empty zip). Not urgent while builds are stopped.

Update 2026-10-29: the owner left D-38 and D-39 to the planner. **D-38 decided:** debugging helper first; the Accessibility service is not added until the owner explicitly approves D-05. **D-39 accepted:** window mode first. See `27`.

## Round 8 to 10 (2026-10-30)

| ID | Decision | Result |
|---|---|---|
| D-41 | Where the pair secret comes from | **Proposed by the planner, owner left technical choices to the planner:** 32 random bytes from the platform's secure random generator, sent once inside the encrypted channel after pairing, kept in secure storage, deleted on Disconnect or Block. Not derived from the QR secret or the handshake hash (both can be known to an observer of the QR or the transcript) |
| D-42 | Discovery tag design | **Decided by the planner:** keyed HKDF tag, 5-minute slots, sender id inside the tag input, no device id on the wire, announce only for Away pairs |

Risk **R-42**: the pair secret does not exist yet, so discovery has nothing real to use until D-41 is built; until then the discovery code is tested with fixed test secrets only. Risk **R-43**: a beacon's tag is stable for up to 5 minutes and the sender's address is visible, so presence of a paired device can be noticed (not identified) by an observer on the same network.

Update 2026-10-30 (later): **D-41 is built** (pair secret message, `PairSecret`, `SecretReceiver`; Built-untested). **R-42** now only concerns the platform parts: secure storage, deletion on Disconnect or Block, and getting random bytes from the operating system.

Decision **D-43** (transport layer) is **proposed** in `28`: QUIC library with our Noise channel inside; waits for the owner's answer and for `Cargo.lock`. **D-44** (how the Rust core is called from Flutter) is **open**, needs its own note.

Update 2026-10-30 (later): **D-43 decided by the planner** (owner: "do what you think is best"): option B in two steps, see `28`. Step 1, the transport core without I/O, is built (`shared/networking`, Built-untested). The library adapter waits for `Cargo.lock` (R-36).

Update 2026-10-30 (later): **D-44 decided by the planner**: `flutter_rust_bridge` v2 with strict rules (secrets stay in Rust, small reviewed surface, platform storage and randomness, pinned versions); see `29`. First slice `app/rust` built. Risk **R-44**: the glue and the real Flutter calls cannot be verified while builds are stopped (D-40); the planner will ask before a build workflow is added.

Update 2026-10-31: the QR pairing ceremony is built in `app/rust` (Built-untested); the host's attempt limiter is not connected yet (risk **R-45**: until it is, a guessing attack on the QR secret is limited only by the 5-minute life and the single-use rule; the secret has 256 bits, so guessing is not realistic, but the limiter must still be connected).

Update 2026-10-31 (later): **R-45 is closed in code** (host attempt limiter connected: 3 failures destroy the QR and lock pairing for 60 seconds). Status Built-untested until the next `ci-check`.

Update 2026-11-02: the part of **R-42** about deleting the pair secret on Disconnect or Block is built in `app/rust/src/roster.rs` (Built-untested). Still platform work: the real secure storage on each system.

Update 2026-11-02: **R-36 is closed** (the owner committed `Cargo.lock`). New rule: CI runs with `--locked`; every new crate or dependency edge needs a matching `Cargo.lock` entry, and for new third-party libraries the owner copies the new lock from the Summary once more.

Update 2026-11-03: **D-43 step 2 started** (QUIC adapter in the isolated crate `shared/quic`). Risk **R-46**: new third-party libraries (quinn, rustls, rcgen, tokio and what they pull in): licences and known advisories must be reviewed from `shared/quic/Cargo.lock` once it is committed; a CI advisory step is still Planned. Risk **R-47**: the outer TLS layer accepts any certificate by design; the safety rests on the Noise channel inside, so the adapter must never be used without it.

Update 2026-11-06: **D-43 step 2 is proven in CI** (QUIC adapter, 4 tests). New risk **R-48**: with the XX handshake a stranger who reaches the host's port learns the host's public identity key during the handshake (it cannot connect further and cannot read anything else). Planned mitigation: a keyed first message for reconnects (pair secret as pre-shared key, found through the discovery tag).

Update 2026-11-06: `shared/input` (G56, G57 core logic) built, Built-untested. The new crate was written into `Cargo.lock` by hand (name and version only, it has no dependencies); if CI says "lock file needs to be updated" the planner fixes it.

Update 2026-11-09: `shared/media` (screen sharing logic) built, Built-untested; written into the root `Cargo.lock` by hand like `shared/input`. The owner has not yet answered the question about allowing one free build workflow (open since round 21). The QUIC lock was committed under the wrong name `shared/quic/cargo.lock` (small "c"); Cargo ignores it on Linux; the correctly named file is in the zip and the wrong one is to be deleted (it would clash on a computer whose file system ignores letter case).

Update 2026-11-10: the app-core engine is built (Built-untested). `app/rust` got two new dependencies (`rld-discovery`, `rld-session`); the entry of `rld-app-core` in the root `Cargo.lock` was edited by hand; if CI says "lock file needs to be updated" the planner fixes it.

Update 2026-11-17: the app-core engine is **Tested in CI** (`engine: 10 passed`; all 266 Rust tests pass: 262 workspace + 4 QUIC). The by-hand `Cargo.lock` edit of round 23 was accepted. Still open: the small-c file `shared/quic/cargo.lock` (owner deletes it), and the question about one free build workflow (R-44, D-40). No new code this round.

Update 2026-11-18: new crate `shared/xfer` (file transfer session, `docs/v3/31`), **Built-untested**: 41 Rust tests written but not yet compiled (no Rust toolchain in the planning environment), 40 Python tests pass. The by-hand `Cargo.lock` entry is the first thing to check if CI complains. The small-c `shared/quic/cargo.lock` is deleted. Still open: the question about one free build workflow (R-44, D-40).

Update 2026-11-18 (later): the file transfer session `shared/xfer` is **Tested in CI** (`rld_xfer: 4 passed`, `xfer_flow: 37 passed`; 307 Rust tests pass in total). The by-hand `Cargo.lock` edit was accepted. The risk note about the lock entry is closed. Still open: the question about one free build workflow (R-44, D-40).

Update 2026-11-18 (clipboard): new crate `shared/clipsync` (clipboard session, `docs/v3/32`), **Built-untested**: 28 Rust tests written but not yet compiled (no Rust toolchain in the planning environment), 27 Python tests pass. The by-hand `Cargo.lock` entry is the first thing to check if CI complains. Still open: the question about one free build workflow (R-44, D-40).

Update 2026-11-18 (later still): `ci-check` #22 is **PASS**: the clipboard session `shared/clipsync` is **Tested in CI** (workspace PASS, 190 Python tests PASS; per-crate count not seen). The by-hand `Cargo.lock` edit was accepted. The owner asked what a "free build workflow" means; see `docs/v3/33-free-build-workflow-options.md`. Still open: the decision (R-44, D-40).

**D-45 (2026-11-18, owner decision):** build workflows are allowed again. One manual workflow `build.yml` builds the Android and the Windows test app (both), publishes one zip per system as a GitHub Release (no Actions artifacts, no commits of binaries, newest 3 kept), uses no third-party actions and stays on the free plan (Actions budget $0). This **supersedes D-40**. See `docs/v3/34-build-workflow.md`. R-44 (the Flutter and Rust joint cannot be checked by `ci-check`) stays open until the bridge is built and a build has run on a phone.

**D-46 (2026-11-18, planner decision, the owner may overrule):** the first real connection uses a small hand-written C interface (`app/ffi`, `dart:ffi`) instead of `flutter_rust_bridge` (D-44): no generator, no new package. See `docs/v3/35`.

**R-49 (2026-11-18):** keys and pair secrets are in small files of the app's private folder, not in the Android Keystore or the Windows credential store. Replace before any real release.
**R-50 (2026-11-18):** the invite text contains the one-time pairing secret; protection is the six-digit comparison and the 5-minute expiry. Send it only through a trusted channel.
**R-51 (2026-11-18):** the app listens on TCP port 47600 while it is open; only paired devices pass the handshake; one live link and one pairing at a time.
**R-52 (2026-11-18):** addresses are remembered from pairing (IPv4, default port, no discovery); they go stale when the router gives new addresses.

Update 2026-11-18 (ci-check #23): the first real connection compiled in Rust at the first try; 4 of its tests failed (a test-helper mistake and a real "Forget" bug), both fixed, not yet re-run. See `docs/v3/35`.
