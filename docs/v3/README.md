# RemoteLinkDesk v3 plan — index (round 2)

**Plan date:** 2026-10-18. **Repository mode:** still documentation-only (Markdown, plus the single approved workflow file delivered separately).
v3 **extends** v1 (`BLUEPRINT.md`) and v2 (`docs/v2/`). Nothing was removed.

## What round 2 adds

Auto-reconnect and disconnect control, nicknames and permission templates, a 3D design system and onboarding, plans and ads, accounts and billing, the 4-layer premium lock, an owner control centre, a game controller, a GitHub-Actions-only build plan with one zip-apply workflow, a licence, name proposal, developer info, handover and project instructions.

## Owner amendments that change earlier rules

These are **explicit owner decisions** that supersede parts of `BLUEPRINT.md` section 19 ("no unnecessary advertising SDKs / analytics") and the round-1 "no server" wording. The safety core is unchanged. Details and mitigations: [14](14-privacy-security-amendments.md).

| Amendment | Replaces | Boundary that stays |
|---|---|---|
| AdMob ads allowed (mobile only) | "No advertising SDKs" | No ads in remote-control surfaces; ad code cannot reach keys, files, screens, clipboard |
| Firebase accounts and billing records allowed | "No data on any server" | Firebase holds **account and subscription data only**; never screens, files, clipboard, keys, device contents or session traffic |
| Razorpay payments (with store-policy caveat) | - | No card data ever touches the app or our database |
| Aggregated usage counters for the owner's graphs | "No analytics" | Counters only, no per-user behaviour tracking, no advertising profile of our own |

## Reading order

| # | File | Topic |
|---|---|---|
| 00 | [Owner brief, round 2 (verbatim)](00-owner-brief-round2-original.md) | Exact words |
| 01 | [Locked requirements G1-G40](01-requirements-round2-locked.md) | What must be built |
| 02 | [Connection lifecycle, nicknames, permission templates](02-connection-lifecycle-nicknames-templates.md) | Auto-reconnect, disconnect, names |
| 03 | [UI/UX 3D design system](03-ui-ux-3d-design-system.md) | Look, motion, themes |
| 04 | [Onboarding and setup flow](04-onboarding-setup-flow.md) | First-run screens |
| 05 | [Plans and feature split](05-plans-and-feature-split.md) | Free, Premium, Premium+, Ultra Premium+ |
| 06 | [AdMob plan](06-ads-admob-plan.md) | Six formats, placements, rules |
| 07 | [Accounts, billing, entitlements](07-accounts-billing-entitlements.md) | Firebase, Razorpay, history |
| 08 | [Four-layer premium lock](08-premium-lock-four-layer.md) | Anti-bypass design and honest limits |
| 09 | [Owner control centre](09-owner-control-center.md) | Prices, graphs, notifications, switches |
| 10 | [Game controller](10-game-controller.md) | Phone as gamepad and more |
| 11 | [Stack, languages, GitHub Actions](11-stack-languages-github-actions.md) | How it is built |
| 12 | [Zip-apply workflow](12-apply-zip-workflow.md) | The one workflow, full text |
| 13 | [Name, licence, copy protection](13-brand-name-licence-protection.md) | Brand and law |
| 14 | [Privacy and security amendments](14-privacy-security-amendments.md) | Reconciling rules |
| 15 | [Developer info](15-developer-info-about.md) | About screen |
| 16 | [Roadmap, decisions, risks (v3)](16-roadmap-decisions-risks.md) | What next |
| 17 | [Claude project instructions](17-claude-project-instructions.md) | Copy-paste text |
| 18 | [Gujarati summary](18-gujarati-summary-v3.md) | Short summary |

Root: [HANDOVER.md](../../HANDOVER.md), [LICENSE.md](../../LICENSE.md).

## Change log

| Date | Change | Requested by |
|---|---|---|
| 2026-10-18 | v3 plan (files 00-18), HANDOVER.md, LICENSE.md, apply-zip workflow | Owner |

## Verified facts used in round 2 (searched 2026-10-18)

| Fact | Effect |
|---|---|
| AdMob has six formats (app open, banner, interstitial, rewarded, rewarded interstitial, native); the Flutter plugin supports Android and iOS, not web or desktop | Ads only on phones and tablets |
| Google Play: in India, developers may use Google Play billing, "user choice billing" next to it, or consumption-only; outside India Play billing is required; UPI Autopay exists inside Play billing | Razorpay-only unlock inside a Play Store app is a policy risk (decision D-14) |
| Firebase: Spark plan cannot deploy Cloud Functions; Cloud Storage needs Blaze since Feb 2026; Firestore free quota about 1 GB, 50k reads and 20k writes per day | Payment verification on the server needs Blaze or another free host (decision D-15) |
| GitHub Free: 500 MB Actions artifact storage and 2,000 minutes a month; **minutes reset monthly, storage does not**; macOS minutes count 10x, Windows 2x; public repos use standard runners free | Delete artifacts; keep macOS builds rare; repo visibility decision |

## Round 3 (2026-10-18, owner answers) — added files and decisions

| # | File | Topic |
|---|---|---|
| 19 | [Release packaging formats](19-release-packaging-formats.md) | One zip per system; `direct/` and `store/` inside; Android `.aab` plus `.apk` |
| 20 | [Free-only operating plan](20-free-only-operating-plan.md) | What is free, what is not, the free server part |

Decisions made by the owner:

| Question | Owner's answer | Effect |
|---|---|---|
| Make the repo private | **Yes** | D-13 resolved: Private |
| Firebase and money | Whole app and panel **free**; **no money for data storage**; "tell me what is free" | D-15 resolved: Firebase **Spark only**; the server part runs on **Cloudflare Workers Free**; see 20 |
| Product name | **Keep RemoteLinkDesk** ("it will do") | D-23 resolved; Setuvyom stays only as a reserved alternative |
| Play Store | Upload `.aab`; every Android build gives **`.aab` and `.apk`** | D-06 resolved; see 19 |
| Other systems | Windows, Linux and others also get direct-run and store formats, **one zip per system** | See 19 |
| Billing store choice (D-14) and signing key choice (D-26) | Not answered yet | Still open |

## Round 9 (2026-10-24)

| # | File | Topic |
|---|---|---|
| 25 | [App shell, splash and icons](25-app-shell-splash-icons.md) | Flutter shell, start animation, icons for every system |
| 26 | [Test builds committed to the repository](26-build-workflow-release-to-main.md) | The manual `build` workflow, outputs, warnings |

## Round 8 (2026-10-22)

| # | File | Topic |
|---|---|---|
| 24 | [Universal ci-check](24-ci-check-universal.md) | The workflow is a fixed "door"; test discovery lives in `tools/ci` |

## Round 4 (2026-10-18)

| # | File | Topic |
|---|---|---|
| 21 | [Account device profiles, auto-link, limits](21-account-device-profiles-auto-link-limits.md) | One profile per signed-in device, subscription shared by the account, auto-link with zero permissions, limits 5 / 11 / 18 / unlimited |

Owner answers: **own signing key** for Android, **public releases-only repository** with pre-release labels, and **coding is paused** until the plan is finished. The Round 4 plan matrix at the end of [05](05-plans-and-feature-split.md) replaces the earlier one.

## Round 5 (2026-10-18)

| # | File | Topic |
|---|---|---|
| 22 | [All systems parity plan](22-all-systems-parity-plan.md) | Equivalents for every system, per-system sign-in, approval, billing, signing; user-raisable device ceiling |

## Round 6 (2026-10-18)

Firebase scope narrowed to accounts, premium and payments; Ultra "25+ (Unlimited)" with permission at the 101st device on the user's own device; old mobile/laptop-only wording broadened to all devices. See the Round 6 sections in [21](21-account-device-profiles-auto-link-limits.md), [07](07-accounts-billing-entitlements.md) and [14](14-privacy-security-amendments.md).

## Round 7 (2026-10-29)

Owner: no more APK or other builds until the full release app for all devices exists; the `build` workflow is deleted by the owner. New feature: the computer's mouse and keyboard also control a connected phone or tablet, and can be used to play phone games.

| # | File | Topic |
|---|---|---|
| 27 | [PC input to phone and game keymap](27-pc-input-to-phone-and-game-keymap.md) | G56, G57: phone window, shared input, game keymap, control paths, security rules, limits |

| 28 | [Transport options (D-43)](28-transport-options-d43.md) | Own UDP layer, QUIC library with Noise inside, or TCP first; recommendation and conditions |

| 29 | [Rust to Flutter bridge (D-44)](29-rust-flutter-bridge-d44.md) | Options, decision, security rules, planned app functions, limit about builds |

| 30 | [What is done, what is left](30-remaining-work-and-order.md) | The whole picture, the real blocker, proposed order |
| 31 | [File transfer session](31-file-transfer-session.md) | Wire format, receiver rules, sender, what the platform must do (Built-untested) |
| 32 | [Clipboard session](32-clipboard-session.md) | Wire format, push and receive rules, what the platform must do (Built-untested) |
| 33 | [Free build workflow, options](33-free-build-workflow-options.md) | What it means, what it costs, options A, B and C (no decision yet) |
| 34 | [Build workflow (Android and Windows)](34-build-workflow.md) | D-45: how it works, steps for the owner, cost, honest limits, way to real connection (Built-untested) |
| 35 | [First real connection](35-first-real-connection.md) | Pair two devices on the same Wi-Fi, connect, ping; the C interface; D-46; risks R-49 to R-52 (Built-untested) |
