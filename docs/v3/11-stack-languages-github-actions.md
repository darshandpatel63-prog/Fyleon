# Stack, languages and GitHub Actions (G7, G8, G28, G39)

## 1. Language choice (security first)

The owner listed Flutter, Godot, Python, Kotlin, C++, C#, React and asked for the **most secure languages**. Decision (proposal, freeze at Phase 1):

| Language | Use | Verdict |
|---|---|---|
| **Rust** | Shared core: protocol, crypto, transport, transfer, lock vault, policy, health engine, file parsing | **Primary for everything security-critical.** Memory-safe, fast, one codebase for every OS |
| **Dart / Flutter** | All UI (3D keys, animations, themes), onboarding, ads, account screens | **Yes**: one UI for Android, iOS, Windows, macOS, Linux. Chosen over React Native/React because the app is not a web app and Flutter gives the custom 3D drawing and 120 fps UI |
| **Kotlin** | Android adapters: screen capture, foreground service, Bluetooth HID, Keystore/biometrics, billing | **Yes**, Android-only glue |
| **Swift** | iOS/macOS adapters (screen broadcast, Keychain, App Attest) | **Yes**, Apple-only glue |
| **C#** | Windows-only helper if the Rust Windows APIs are not enough | **Optional**; prefer Rust with Windows bindings to keep one toolchain |
| **C++** | Only where an OS or driver forces it (for example a virtual gamepad or display driver) | **Isolated, minimal, fuzzed**; never for networking or crypto |
| **TypeScript** | Only the tiny serverless webhook/lease component if option B in [07](07-accounts-billing-entitlements.md) is chosen | Only there |
| Python | Build and test scripts in CI only | **Not shipped** (hard to protect, slow, large) |
| Godot | Not used | A game engine; weak native accessibility, text input and system integration for a utility app. Reconsider only for a separate game product |
| React / web | Not used | The owner does not want a web app (G28) |

Rust core talks to Flutter through a generated bridge (reviewed). The **lock vault and keys live in Rust**, outside the Dart layer.

## 2. Build only through GitHub Actions (G8)

No local builds are assumed; the owner works from a phone. Everything is built, tested and packaged in GitHub Actions, then downloaded or published.

| Target | Runner | Cost note (verified) |
|---|---|---|
| Android APK/AAB | Linux | Cheapest; the main target |
| Windows installer | Windows | Minutes count 2x |
| Linux package | Linux | Cheap |
| macOS / iOS | macOS | Minutes count **10x**; build only on release tags |
| Rust tests, fuzzing, security checks | Linux | Cheap |

### GitHub Free limits (verified 2026-10-18)

| Item | Value |
|---|---|
| Artifact storage (private repos, Free plan) | **500 MB**, shared by artifacts and packages |
| Minutes (private repos, Free plan) | **2,000 per month**, reset monthly |
| Public repos on standard runners | Free minutes |
| Windows / macOS multipliers | 2x / 10x |

### Important correction to the owner's plan

The owner expects the 0.5 GB storage limit to **reset next month**. According to GitHub's billing page, **minutes reset every month but artifact storage does not**. So waiting will not free the space: old artifacts and packages must be **deleted**. The owner should open Settings, Billing and Plans, then usage, remove old artifacts/caches/packages, and confirm usage drops. Until storage is free, any workflow that **uploads artifacts** may fail or cost money.

### Storage-safe CI rules (for the future workflows)

1. Artifacts get `retention-days: 1`; only the final signed file is uploaded.
2. Prefer **GitHub Releases** for distribution; check that release assets are not counted in Actions storage (verify in billing docs before relying on it).
3. No Docker image publishing to Packages.
4. Caches only for the Rust and Flutter toolchains, small, and pruned.
5. One matrix job per target, no duplicate builds; macOS only on tags.
6. A scheduled cleanup workflow deletes old artifacts and caches (added later).
7. Set a spending limit of **0** in billing so nothing is ever charged without consent.

### Only one workflow now (G39)

Until the owner says the limit is fixed, the repository has exactly **one** workflow: [12-apply-zip-workflow.md](12-apply-zip-workflow.md). It uploads no artifacts, uses no cache and uses no third-party actions. Draft future workflows are kept here **as text only**, so they do not run:

| Future workflow (inert) | Purpose |
|---|---|
| `ci-check` | Format, lint, unit tests, dependency audit, secret scan |
| `build-android` | Signed APK/AAB on Linux |
| `build-windows`, `build-linux` | Installers |
| `build-apple` | macOS/iOS on tags only |
| `security-regression` | Runs the T-01..T-30 map ([../v2/12](../v2/12-security-privacy-threat-model.md)) |
| `release` | Sign, checksum, publish to Releases |
| `cleanup` | Weekly deletion of old artifacts and caches |

Signing keys and store credentials are **GitHub encrypted secrets**, never in files. Pin third-party actions to full commit hashes, give each job the least token permission, protect the main branch.

### Pushes made by the workflow

Commits pushed with the default token do **not** start other workflows (a GitHub safeguard, general knowledge, verify). So a future build workflow must also have a manual trigger or a trigger that does not depend on the zip-apply commit.

## 3. Testing with one Android phone (G7)

| Target | How it is tested now |
|---|---|
| Android phone (real) | The owner installs the build and runs a checklist |
| Android emulator | CI on Linux (where hardware acceleration is available) |
| Windows | Headless unit and integration tests on the Windows runner; **no GUI test device**, so screen features are marked **built, untested** until a real PC is used |
| Linux | Headless tests on the Linux runner |
| macOS / iOS | Compile and unit tests on macOS runner when budget allows; marked **built, untested** |
| TV / Watch | Android TV emulator in CI later; watch **built, untested** |
| Network, crypto, transfer, policy | Platform-independent Rust tests: this is most of the security risk, and it can be tested fully in CI |

Honesty rule: a feature is "Tested" only on a device where it was really run.

## 4. Free third-party services needed

| Service | Use | Plan |
|---|---|---|
| GitHub | Code, Actions, Releases | Free plan (decision on private or public: D-13) |
| Firebase | Auth, Firestore, Remote Config, Cloud Messaging, App Check | Spark or Blaze with budget (D-15) |
| AdMob | Ads on phones | Free |
| Razorpay | Payments | Per-transaction fees |
| Google Play / Apple developer accounts | Distribution | Paid yearly/once; developer verification for Android (see [../v2/17](../v2/17-study-report.md)) |

## Round 3 update (2026-10-18)

1. **Repository is private** (owner decision). Free minutes are therefore the private-repo allowance (2,000 a month), and macOS runs cost 10x, so Apple builds are deferred and run on tags only ([20](20-free-only-operating-plan.md)).
2. **Releases:** sources checked on 2026-10-18 say release assets are stored apart from the shared artifact pool (per-file limit 2 GiB, up to 1,000 assets per release). Confirm on GitHub's billing page before the first release. Since a **private** repo's releases are not public, user downloads come from a separate **public releases-only repository** ([19](19-release-packaging-formats.md)).
3. **Cache correction:** the Actions **cache has its own 10 GB allowance** and does not use the 500 MB artifact pool.
4. **Deleting artifacts is not instant:** the usage meter can lag for a day or more; builds should wait until it shows free space.
5. **Output of every build** is one zip per system with `direct/` and `store/` folders; Android always contains `.aab` and `.apk`. See [19](19-release-packaging-formats.md).
6. Still **only one workflow** until the owner says otherwise.
