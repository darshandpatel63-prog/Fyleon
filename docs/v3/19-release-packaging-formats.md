# Release packaging: one zip per system, two kinds of file inside (round 3)

Owner request: when GitHub builds the app, **every system gets its own zip**, and inside that zip are **both** the files that run **directly** (install or open without a store) **and** the files that go to the **store**. If one system has two formats, they share **one zip**. Android must contain **`.aab` and `.apk`**.

> Status: **Planned**. No build workflow may be added yet (only the zip-apply workflow exists). This file is the specification for the future `build-*` and `release` workflows.

## 1. Zip layout (same for every system)

```
RemoteLinkDesk-<version>-<system>.zip
├─ direct/            files a user can install or run without any store
├─ store/             files to upload to the store for that system
├─ SHA256SUMS.txt     checksum of every file
├─ INSTALL.txt        steps in English and Gujarati (how to install / how to upload)
├─ RELEASE-NOTES.txt  what changed
├─ LICENSE.md         proprietary licence
└─ THIRD-PARTY-NOTICES.txt
```

Name example: `RemoteLinkDesk-1.0.0-android.zip`. A system with no real direct or store format still gets both folders, with a short `NOT-AVAILABLE.txt` that explains why (never an empty promise).

## 2. What goes in each system's zip

| System (zip) | `direct/` (runs without a store) | `store/` (upload to a store) | Notes |
|---|---|---|---|
| **android** (phone, tablet) | `…-universal.apk`, `…-arm64-v8a.apk`, `…-armeabi-v7a.apk`, `…-x86_64.apk` | `….aab` for **Google Play** | APK = install by tapping the file. AAB = only Play accepts it; Play builds the phone-specific APKs |
| **android-tv** | TV `.apk` | TV `.aab` | Same rules; leanback/TV UI flavour |
| **wear-os** | `.apk` (adb install) | `.aab` | Separate Play listing for watches |
| **windows** | `…-setup.exe` (installer), `…-portable.zip` (unzip and run), optional `.msi` | `.msix` (Microsoft Store) | Host service needs admin once; installer explains why. x64 first, ARM64 later |
| **linux** | `.AppImage` (runs on most distros), `.deb`, `.rpm`, `.tar.gz` | Flatpak bundle plus manifest (Flathub), `.snap` (Snap Store) | x86_64 first, aarch64 (Raspberry Pi) later |
| **macos** | `.dmg` and a zipped `.app` | Mac App Store `.pkg` **(see limits)** | Notarization needs an Apple developer account |
| **ios** | none for the public (see limits) | `.ipa` for App Store Connect / TestFlight | Needs an Apple developer account |

### Android specifics

- Every APK and the AAB are **signed**. The keystore lives only in **GitHub encrypted secrets** (base64) and in the owner's offline backup, never in the repo.
- Upload `….aab` to Play Console. Play re-signs with the **app signing key**.
- **Signature question (decision D-26):** if Play uses a Google-generated app signing key, the **direct APK has a different signature**, so users cannot update a Play install with the direct APK or the reverse. Choose one: (a) let Play use **our own key** (upload it at the first release) so both match; (b) accept that Play and direct installs are separate. Recommended: (a).
- The R8/obfuscation **mapping file and debug symbols** are **not** in the public zip. They are kept private for crash decoding.
- Minimum Android version and the Android developer-verification status are checked at release time (see [../v2/17](../v2/17-study-report.md)).

### Windows specifics

- **Free signing path:** the Microsoft Store signs MSIX packages for free, and registration is now free for individuals and companies (verified 2026-10-18). Non-game apps may also use their own in-app commerce there, so Razorpay is allowed on Windows.
- A **direct** installer outside the store is not signed unless the owner buys a code-signing certificate, so Windows SmartScreen shows a warning. `INSTALL.txt` explains "More info, Run anyway". Honest limit; free fix = distribute through the Store.

### Linux specifics

Everything is free (AppImage, deb, rpm, Flathub and Snap Store need no fee). Flatpak/Snap sandboxes restrict screen capture and input injection and need portal permissions; direct packages have fewer limits. Documented per package.

### macOS and iOS limits (honest)

- Apple's **Developer Program costs money** per year and is needed for notarization (macOS direct) and for any iOS distribution. Without it, CI can still **compile**, but the result is not installable by normal users.
- The **Mac App Store** requires the app sandbox, which blocks the screen-recording-plus-input-injection behaviour a remote-control host needs (to be verified). A store build may have to be **controller-only**; the full host is distributed directly (notarized).
- **iOS** has no public direct-install format. Test builds go through TestFlight; sideloading is for personal testing only.
- Because of these costs, **Apple targets are deferred** under the free-only rule ([20](20-free-only-operating-plan.md)); the zips for them stay "Planned".

## 3. Build and storage plan (matches the free-only and storage-safe rules)

| Step | Plan |
|---|---|
| One job per system | Builds in parallel; macOS only on release tags (10x minutes) |
| Package | A `package` step makes the system zip with the layout above and the checksum file |
| Where the zips go | (1) **Release in the private repo** for the owner to download and test; (2) **a separate public "releases-only" repository** (no source code) that receives the same zips as Release assets so ordinary users can download, because a private repo's releases are not public |
| Why not artifacts | Actions artifacts count against the shared **500 MB** pool; release assets are stored separately (sources: per-file limit 2 GiB, up to 1,000 assets per release). Verify in the current GitHub docs before relying on it |
| Artifacts anyway | `retention-days: 1`, and only for intermediate hand-offs between jobs |
| Cache | Actions cache is a **separate 10 GB allowance** (verified), so toolchain caches are fine |
| Token for the public mirror | A **fine-grained token limited to that one repository** (contents write), stored as an encrypted secret, rotated on schedule |
| After deleting old artifacts | GitHub's usage meter can take a day or more to drop; plan builds after it shows free space |
| Never | Real keys in logs or files; unsigned zips described as signed |

### Future workflow set (inert text only)

`build-android` (aab + apks), `build-android-tv`, `build-wear`, `build-windows` (setup.exe, portable, msix), `build-linux` (AppImage, deb, rpm, tar.gz, flatpak, snap), `build-macos`, `build-ios` (tags only), `package-and-release` (collects, checksums, makes the zips, publishes to both release locations), `cleanup`. They are added **one at a time** after the owner confirms the storage is free.

## 4. Acceptance (when workflows exist)

Each system zip unpacks to exactly the layout above; `SHA256SUMS.txt` verifies; the Android zip contains one `.aab` and the APKs; an APK installs on the owner's test phone; the AAB passes Play's upload check; Windows and Linux direct files start on a clean machine (or are marked **built, untested**); no secret appears in any file or log.

## Round 4 update (2026-10-18): public releases and signing

- **Own signing key (D-26):** the Android app signing key is created by the owner and uploaded to Play at the first release, so a Play install and a direct APK have the **same signature** and can update each other. The key is stored only as a GitHub encrypted secret and in **two offline backups**. Loss of this key is serious; the recovery plan is written before the first release.
- **Public releases (D-27):** a separate public repository holds **only release files and a short README**. Because testing is incomplete, each release is marked **pre-release** and every zip contains `TESTED-STATUS.txt` listing, per system and feature, **Tested on a real device / Built, untested / Planned**. Nothing is described as stable until the owner says so.

## Round 5 note (2026-10-18)

Signing identities exist for **every system**, not only Android; see the table in [22](22-all-systems-parity-plan.md) section 4. `TESTED-STATUS.txt` must list the status of each feature on each system.

## Update 2026-11-18

Test builds now follow the zip rule in a light form (`direct/`, `store/`, `SHA256SUMS.txt`, `INSTALL.txt` in English and Gujarati, `BUILD-INFO.txt`), made by `tools/build/make_zip.py` and published as a GitHub Release (`docs/v3/34`). The full layout of this file (release notes, third-party notices, signed files, all four Android APKs) is still **Planned** for the real release workflow.
