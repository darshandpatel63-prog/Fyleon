# What a "free build workflow" means (options, no decision yet)

Written 2026-11-18 because the owner asked. **Nothing here is built or enabled. No workflow was added.** D-40 stays: no builds until the owner says yes.

## What it is

`ci-check` only runs tests. It never makes an app. A **build workflow** is a second manual button on GitHub Actions that makes the real app files on GitHub's free computers:

* Android: one `.apk` (install directly on a phone) and one `.aab` (for Google Play).
* Windows: a zip with the program (an installer or Store package comes later).

Yes, it is exactly the part about making the Android app and the Windows app. Each build would give one zip per system with `direct/` and `store/` folders (`docs/v3/19`).

## Why it matters now

The logic crates (pairing, engine, media, input, file transfer, clipboard) are tested, but no screen uses them yet. The Flutter screens and the Rust logic are joined by `flutter_rust_bridge` (D-44), and that joint cannot be checked by `ci-check` (R-44). The last builds (2026-10-27) are interface previews only: real connections are not in them. A build workflow is the way to see real screens on the owner's phone and to try screen sharing between two devices.

## What it costs (checked 2026-11-18 on GitHub's pages)

| Item | GitHub Free, private repository |
|---|---|
| Actions compute | included value of $12 a month (about 2,000 Linux minutes); since 28 October 2026 it is one dollar pool |
| Linux minute | $0.006 (Android build) |
| Windows minute | $0.010 (Windows build) |
| Artifact storage | 500 MB, shared with Packages; this is what filled up before |
| Cache | 10 GB per repository, separate |
| Alerts | an e-mail at 90% and 100% of the included usage |

A Flutter Android build takes roughly 5 to 10 minutes and a Windows build roughly 8 to 15 (an estimate, to be measured), so one build costs a few cents of the $12. To be sure that nothing is ever charged: set the budget or spending limit for Actions to **$0** in the GitHub billing settings (the plan already says so in `docs/v3/20`). Then a build simply fails when the free amount is used up; it never asks for a card.

## Options

| Option | How | Good | Careful |
|---|---|---|---|
| A (suggested) | One manual workflow `build.yml`, **Android first**. No artifacts. The result is put in a GitHub Release (or in `releases/`) | Needs only the owner's one Android phone. No Actions storage used | Files in the repository grow it for ever (about 40 MB per build); a Release does not. I will check the exact storage rules of Releases before writing it |
| B | A, plus a Windows job on the same button | Windows test later | Needs a Windows PC to try it; costs 1.7 times more per minute |
| C | Keep waiting | Nothing can go wrong | No real screens; R-44 stays open; the risk of the glue code growing without a test |

## What I need from the owner

Only a clear yes or no for option A (and later B). The old `build.yml` text is kept in `docs/v3/archive-build-workflow.yml.txt` and would be reused after a review.

## Change log

| Date | Change |
|---|---|
| 2026-11-18 | Created |

## Update 2026-11-18: decided

The owner chose to build **Android and Windows both** (option B), because the apps can only be tested when two devices connect to each other. Done as described in `docs/v3/34-build-workflow.md` (decision D-45).
