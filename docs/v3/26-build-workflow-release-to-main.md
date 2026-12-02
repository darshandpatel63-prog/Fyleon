# Test builds committed straight to the repository (round 9)

Owner request: build test apps for Android, Windows and the other systems with GitHub, **without artifacts**, and **commit the files directly into the right place on `main`**; nothing may start by itself, the owner presses Run on each one.

## How it works

1. The workflow `.github/workflows/build.yml` (delivered separately, created once by hand) has a **platform** dropdown: `android`, `windows`, `linux`, `macos`, `ios`, or `android-windows-linux` (the three cheap ones together). It starts **only** when you press **Run workflow**.
2. It runs `tools/build/build.sh <system>`, which: installs Flutter **3.47.1** (falls back to `stable` if the tag is missing), copies the language files into the app, creates the system's project folder with `flutter create` the first time, applies icons and names, builds, and packs the result.
3. `tools/build/publish.sh` commits to `main`: `releases/<system>/` (the files) and, the first time, `app/<system>/` (the generated project folder). **No artifact is uploaded, no cache is used.**

## What you get

| System | Files in `releases/<system>/` | Note |
|---|---|---|
| Android | `RemoteLinkDesk-android-test.apk`, `.aab` | Debug-signed: installs on your phone; **cannot** go to Google Play |
| Windows | `RemoteLinkDesk-windows-test.zip` | Unzip and run the .exe; SmartScreen may warn |
| Linux | `RemoteLinkDesk-linux-test.tar.gz` | Unpack and run `remote_link_desk` |
| macOS | `RemoteLinkDesk-macos-test.zip` | Not notarized: right-click, Open |
| iOS | `RemoteLinkDesk-ios-unsigned-test.zip` | **Cannot be installed** on a normal iPhone; only proves the build works |

Every folder also has `BUILD-INFO.txt` (commit, date, Flutter version, sizes, SHA-256, what the file is) and `SHA256SUMS.txt`. Only the **latest** build is kept in each folder (fixed file names).

To install the APK from your phone: open the repository in the browser, go to `releases/android`, open `RemoteLinkDesk-android-test.apk`, choose Download raw file (the repository is private, so you must be logged in), then open the file and allow "install unknown apps" for the browser.

## Honest warnings

* **The repository grows.** Git keeps every old version of a binary file. A build adds roughly 15 to 60 MB to the repository history (Android about 20 to 25 MB for the APK plus the AAB). GitHub advises keeping a repository under about 1 GB, so after roughly 15 to 30 builds this method should be switched to GitHub Releases or a single-commit `releases` branch (decision **D-37**). The scripts refuse any file over 90 MB (GitHub blocks 100 MB).
* **Costs of free minutes:** Windows counts 2x, macOS and iOS count **10x** of the 2,000 free minutes a month. Run macOS and iOS rarely.
* **First runs may fail.** Nobody has compiled this app yet and the Flutter and Android tools change often. If a run turns red, send a screenshot of the failed step; fixes are small.
* **This is not a store release.** Store-ready packages (signed, `.aab`, `.msix`, and so on) follow the plan in [19](19-release-packaging-formats.md).
* **Commits made by this workflow do not start other workflows** (a GitHub safeguard), so `ci-check` must be started by hand as before.

## Rules for the future

* Add or change build steps in `tools/build/build.sh`, never in the workflow file.
* The repository now has three workflows: `apply-zip-update.yml`, `ci-check.yml` (universal) and `build.yml`. All start by hand only.

## Full text of the workflow

```yaml
# build (test builds). Put this at .github/workflows/build.yml
#
# Starts ONLY when you press "Run workflow" and choose a system. Nothing runs by itself.
# It builds the RemoteLinkDesk TEST app and commits the files DIRECTLY into the repository,
# in releases/<system>/ (no artifacts, so the Actions storage is not used).
# All the work is done by tools/build/*.sh in the repository, so this file should not need edits.
#
# Cost note: Windows minutes count 2x and macOS/iOS minutes count 10x of your free 2,000 minutes.
name: build

on:
  workflow_dispatch:
    inputs:
      platform:
        description: "Which system to build"
        required: true
        default: android
        type: choice
        options:
          - android
          - windows
          - linux
          - macos
          - ios
          - android-windows-linux

permissions:
  contents: write

concurrency:
  group: build-and-publish
  cancel-in-progress: false

jobs:
  android:
    if: ${{ inputs.platform == 'android' || inputs.platform == 'android-windows-linux' }}
    runs-on: ubuntu-24.04
    timeout-minutes: 60
    defaults:
      run:
        shell: bash
    steps:
      - name: Get the code
        env:
          GITHUB_TOKEN: ${{ github.token }}
        run: |
          git clone --quiet --depth 1 --branch "${GITHUB_REF_NAME:-main}" "https://x-access-token:${GITHUB_TOKEN}@github.com/${GITHUB_REPOSITORY}.git" repo
      - name: Build
        run: bash repo/tools/build/build.sh android
      - name: Commit the files to the repository
        run: cd repo && bash tools/build/publish.sh android

  windows:
    if: ${{ inputs.platform == 'windows' || inputs.platform == 'android-windows-linux' }}
    runs-on: windows-latest
    timeout-minutes: 60
    defaults:
      run:
        shell: bash
    steps:
      - name: Get the code
        env:
          GITHUB_TOKEN: ${{ github.token }}
        run: |
          git clone --quiet --depth 1 --branch "${GITHUB_REF_NAME:-main}" "https://x-access-token:${GITHUB_TOKEN}@github.com/${GITHUB_REPOSITORY}.git" repo
      - name: Build
        run: bash repo/tools/build/build.sh windows
      - name: Commit the files to the repository
        run: cd repo && bash tools/build/publish.sh windows

  linux:
    if: ${{ inputs.platform == 'linux' || inputs.platform == 'android-windows-linux' }}
    runs-on: ubuntu-24.04
    timeout-minutes: 60
    defaults:
      run:
        shell: bash
    steps:
      - name: Get the code
        env:
          GITHUB_TOKEN: ${{ github.token }}
        run: |
          git clone --quiet --depth 1 --branch "${GITHUB_REF_NAME:-main}" "https://x-access-token:${GITHUB_TOKEN}@github.com/${GITHUB_REPOSITORY}.git" repo
      - name: Build
        run: bash repo/tools/build/build.sh linux
      - name: Commit the files to the repository
        run: cd repo && bash tools/build/publish.sh linux

  macos:
    if: ${{ inputs.platform == 'macos' }}
    runs-on: macos-latest
    timeout-minutes: 90
    defaults:
      run:
        shell: bash
    steps:
      - name: Get the code
        env:
          GITHUB_TOKEN: ${{ github.token }}
        run: |
          git clone --quiet --depth 1 --branch "${GITHUB_REF_NAME:-main}" "https://x-access-token:${GITHUB_TOKEN}@github.com/${GITHUB_REPOSITORY}.git" repo
      - name: Build
        run: bash repo/tools/build/build.sh macos
      - name: Commit the files to the repository
        run: cd repo && bash tools/build/publish.sh macos

  ios:
    if: ${{ inputs.platform == 'ios' }}
    runs-on: macos-latest
    timeout-minutes: 90
    defaults:
      run:
        shell: bash
    steps:
      - name: Get the code
        env:
          GITHUB_TOKEN: ${{ github.token }}
        run: |
          git clone --quiet --depth 1 --branch "${GITHUB_REF_NAME:-main}" "https://x-access-token:${GITHUB_TOKEN}@github.com/${GITHUB_REPOSITORY}.git" repo
      - name: Build
        run: bash repo/tools/build/build.sh ios
      - name: Commit the files to the repository
        run: cd repo && bash tools/build/publish.sh ios
```


## Update 2026-10-29: workflow deleted by the owner

The owner no longer needs demo builds and deletes `build.yml`; no APK or other build is wanted until the full release app for all devices exists (D-40). This file and `tools/build/` stay as history and as the starting point for the real release build later. Known bug before reuse: the Windows packaging step produced an empty zip (R-41). Existing `releases/` files stay for now (see D-37 about repository size).
