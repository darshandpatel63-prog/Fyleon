# CODE_STUDIO_PLAN.md - Fyleon Code Studio + Forge + Actions (master plan)

Status: PLAN (session 37). Merges: `Fyleon_Coding_Studio.md` (spec v1, Gujarati), `Fyleon_Advanced_Coding_Studio_Specification.md` (spec v2)
and the unified prompt (3 systems). Repo audited: **Flutter 3.47 / Dart, Riverpod 2, Android only today** (no ios/windows/macos/linux folders yet).
Nothing below is "done" unless marked [x]. Honest rule: no fake / simulated features; unfinished items are shown as "Coming".

## 1. Audit result (what already exists, reuse it, do not rewrite)
| Need | Existing | Action |
|---|---|---|
| Editor | `features/editor/editor_screen.dart` (colours, undo, find/replace, Problems, symbol bar, 1.5 MB limit) | extend: tabs, big files |
| Web preview | `features/preview/` (local 127.0.0.1 server + WebView, Phone/Tablet/Desktop) | extend: console, multi-file, frameworks |
| ZIP | `features/viewer` archive viewer (list, extract, zip-slip safe) | build ZIP workspace on top |
| File ops | `files/data/file_ops.dart`, trash, safe folder | reuse for project explorer + backups |
| Ads | `features/ads/*` (banner, native, interstitial, rewarded, caps via remote settings) | see section 6 |
| CI | `.github/workflows/android.yml` (debug/release + now version input) | keep |
| Desktop | none (Android first) | Studio core in pure Dart under `features/codestudio/core`, UI adaptive |
| Missing | project model, tabs, git, terminal, Forge, Actions, GitHub client, secure token store | build in phases |

Technical limits (honest): iOS cannot run APK/EXE; Android has no ordinary Linux shell (only app sandbox; Termux / downloadable userland optional);
no Docker on phones; Android builds on a phone need huge SDK downloads (use GitHub Actions or a desktop for those); background work is limited by Android
(WorkManager / foreground service with visible notification); GitHub features depend on token permissions and plan; store review rules; payments only via in-app purchase.

## 2. Architecture
```
lib/features/codestudio/
  core/       project model, workspace (folder | zip), file index (lazy), diagnostics (pure Dart, desktop + Android)
  editor/     tabs, split view, search hub  (reuses features/editor)
  preview/    reuses features/preview
  zipws/      virtual ZIP workspace
  terminal/   starts only when opened
  git/        local git (own implementation or libgit2 later) + GitHub REST client
  github/     auth (device flow), repos, workflows, runs, logs, artifacts, releases, backup
  forge/      parser, validator, runner, state, logs   -> section 4
  actions/    action registry + built-in actions       -> section 5
  automation/ ONE Automation Center UI (lists GitHub / Forge / Actions + history)
  security/   secret store (Keystore/Keychain), permission prompts, confirmations
```
Lazy rule (spec v2 s16): at app start only the shell loads. Terminal, Forge runner, preview server, indexer, git polling, GitHub calls start only after a visible user action. Every long task shows state + Stop button.

Android + desktop together: UI is adaptive (phone = bottom sheets, extra key row, gestures; wide screens = side panels, split view, shortcuts). Core logic has no `dart:ui` and no Android-only code; platform bits sit behind interfaces (`ProcessRunner`, `SecretStore`, `Scheduler`). Desktop folders are created in the platform phase (P10) but every phase must keep core code desktop-clean and tested with `flutter test` (no device needed).

## 3. Phases (each = one or more sessions, each ends with tests + docs + ZIP)
| Phase | Content | Status |
|---|---|---|
| CS0 | Features page (new tab), Code Studio entry page (honest status list), banner policy, bigger/video native ads, version input in build workflow, this plan | [x] session 37 (code written, not compiled) |
| CS1 | Project model (folder), Project explorer (tree, create/rename/delete to Trash with confirmation), multi-tab editor, recent projects, search in project | [x] session 38 (code written, not compiled). Backup-before-destructive-op moves to CS7 |
| CS2 | Editor upgrade: extra key row, cursor/selection gestures, split view, desktop shortcuts, big-file mode, local history/diff, bracket match, code folding where possible | [x] session 39-40 (not compiled): history/diff, cursor pad + key row, shortcuts, split view, bracket jump, big-file mode. NOT done: code folding |
| CS3 | Preview Studio: multi-page sites, console + error capture, hot reload on save, framework levels (static first) | [x] session 41 (not compiled). Levels: static + SPA output yes, Node dev servers no |
| CS4 | ZIP virtual workspace: browse/edit/preview/bug-scan without extracting; save dialog = same ZIP / new ZIP / extract; temp-file + verify + atomic replace, optional protected backup | [x] session 42 (not compiled). Bug-scan inside ZIP comes with CS5 |
| CS5 | Bug Reporter: per-file badge + project Problems panel (JSON, HTML/CSS/JS, YAML incl. Forge schema, Python/Dart via simple checks; external analyzers only if installed) | [x] session 43 (not compiled). Forge schema check comes with CS9 |
| CS6 | Secure store + GitHub connect (OAuth device flow, least-privilege scopes, token in Keystore/Keychain, disconnect/revoke guide) | [x] session 44 (not compiled; needs owner's OAuth App Client ID) |
| CS7 | Git + GitHub core: clone/status/diff/commit/push/pull, conflict detection (never silent overwrite), backup to own repo with preview of exactly what is uploaded, backup history + restore | |
| CS8 | **GitHub Actions** integration (section 7) | |
| CS9 | **Fyleon Forge** engine v1 (section 4): schema, validator, runner for built-in steps, run monitor | |
| CS10 | **Fyleon Actions** library v1 (section 5) + user-made actions + Automation Center UI | |
| CS11 | Terminal (levels: built-in command set -> optional runtime packs -> Termux/desktop shell), dangerous-command confirmation | |
| CS12 | Desktop targets (Windows/Linux/macOS folders + CI), tablet layouts, desktop shortcuts | |
| CS13 | Dev toolkit (JSON/Base64/hash/regex/diff/colour), extensions (themes, snippets), optional local AI (off by default; AI Vault later) | |
| CS14 | Hardening: performance, accessibility, security review, release gate (section 9) | |
Order may change after owner feedback, but CS6-CS10 are done as one coordinated group so GitHub Actions, Forge and Actions stay consistent.

## 4. Fyleon Forge (local engine) - canonical layout (the ONLY one)
```
<project>/.fyleon/forge/
  workflows/*.forge.yml | *.forge.yaml   <- workflows (canonical)
  actions/        project-owned reusable actions (action.fyleon.yml each)
  scripts/        optional project scripts
  config/         forge.json (limits, retention), permissions.yml
  state/          run state / checkpoints
  logs/           run logs (retention setting)
  artifacts/      outputs (APK, ZIP, reports)
  cache/          optional, size-limited
```
Folders are created only when first needed. The old idea `flows/check.yml` of spec v1 is NOT used; its ideas (limits, when-triggers, needs, steps library, restricted mode for imported files) move into `workflows/*.forge.yml` and `actions/`. Never store Forge files in `.github/workflows/` and never store GitHub files in `.fyleon/forge/`.

Schema (versioned, JSON-Schema shipped, unknown keys = validation error):
```yaml
schema: fyleon.forge/v1
name: Project checks
description: Validate and zip the project
on: { manual: true }            # also later: before_commit, file_change, schedule (OS permitting)
inputs:
  version: { type: string, default: "0.8.0" }
permissions: { workspace: read-write, network: deny, github: none }
resources: { timeout_minutes: 10, max_memory_mb: 512, only_charging: false, only_wifi: false }
env: { MODE: check }
jobs:
  validate:
    steps:
      - name: Backup first
        uses: fyleon/backup-local@v1
        with: { target: "backups/" }
      - name: Check JSON files
        uses: fyleon/validate-json@v1
  package:
    needs: validate
    if: ${{ inputs.version != '' }}
    steps:
      - uses: fyleon/zip-create@v1
        with: { source: ".", output: "build/app-${{ inputs.version }}.zip" }
      - run: echo done          # shell step: only where a shell exists, with confirmation on first run
```
Rules: validate before run (line/column errors); secrets only as references (`secrets.NAME`, values in Keystore, masked `****` in logs); confirmation gate for destructive steps; timeouts, cancel, safe retry (only idempotent steps); one heavy workflow at a time on mobile; checkpoint on interruption, resume only with consent; each step logged as LOCAL; steps that talk to GitHub are labelled GITHUB. Imported workflows start in Restricted mode. We do NOT promise GitHub-Actions-YAML compatibility.
Sample workflows shipped as templates: ci, android-build (desktop/remote only; on phone it triggers GitHub Actions instead), website-checks, archive-validation, project-backup, github-backup, sync, custom.

## 5. Fyleon Actions (reusable action library)
Action definition `action.fyleon.yml`: `id` (`fyleon/zip-create`), `name`, `description`, `version`, `inputs` (required/optional), `outputs`, `permissions`, `platforms`, `requires` (tools/runtimes), `resources`, `validation`, `on_error`, logs. Built-ins are Dart classes registered in an `ActionRegistry`; user actions are YAML compositions of built-ins/shell steps. An action can touch only paths/accounts granted in its permissions (checked by the runner, not by the action).
Built-in set (v1 = local, no account needed): backup-local, restore-local, zip-create, zip-validate, checksum, copy/move/rename/organize, duplicate-finder, cleanup-temp, validate-json/html/yaml, project-export/import, report-generate.
GitHub set (needs connection + permission): backup-to-repo (branch/commit), commit-push, sync-selected, download-repo-files, create-release (+assets), trigger-workflow, get-run-result, download-artifact, repo-status, create-issue/PR.
A local action never needs GitHub; if GitHub is disconnected, local flows still run.

## 6. Ads plan for Code Studio (owner rules)
- **Banner: shown on all normal screens, but NEVER while the user writes code** (editor screen for new or existing files, Code Studio editor tabs). Enforced by test `test/session37_test.dart` (the editor files must not contain `BannerAdWidget`).
- Other ads allowed (capped, never blocking): large native ad on the Features page and Code Studio home (no banner there either is fine, native only); interstitial AFTER the user closes the editor / finishes a build or backup, with the existing frequency caps; rewarded ad for premium editor themes / extra fonts. Ads never delay opening or saving a file and never cover the editor, toolbar or key row.
- **Native ads everywhere are now LARGE** (AdMob "medium" template with picture or VIDEO area, video starts muted, 300-400 dp tall) instead of banner-size. Default spacing raised from every 4 to every 6 items (remote `nativeEvery`) so big ads do not flood lists.

## 7. GitHub Actions integration (official platform, native `.github/workflows/*.yml|yaml`)
Via GitHub REST API with the user's own token (device flow; scopes asked per feature: `repo`/`workflow` for runs & dispatch, none for public read). Implement step by step, each marked done only after real test:
list repos/workflows, view workflow file, runs + history, run detail (jobs/steps/status), logs download, manual `workflow_dispatch` with inputs, cancel, re-run (all / failed jobs), artifacts list + download, check-run annotations (validation errors), edit workflow in editor + commit after confirmation, permissions/secrets NAMES (never values), releases/deployments info. Not possible from API: some org policies, secret values, hosted-runner minutes display varies. Phone can start the Android build the owner uses today (inputs: debug/release, version).

## 8. Backup and sync design
Targets: local folder / ZIP, own GitHub repo (branch `fyleon-backup/<project>`), Google Drive later (user's own). Flow: choose project, folders/files -> **preview list of exactly what changes** -> confirm -> upload (temp commit, resumable) -> history. Conflict = remote newer -> stop and ask (never overwrite silently). Restore = preview + confirm + protected local backup first. Schedules only where OS allows (WorkManager, needs Wi-Fi/charging options); no automatic upload of the whole device. Tokens only in Keystore/Keychain, never in logs/files/errors.

## 9. Conflict-resolution report (spec v1 vs v2 vs unified prompt)
| Topic | v1 | v2 | Decision |
|---|---|---|---|
| Forge dir | `.fyleon/forge/flows/*.yml` | `workflows/*.forge.yml` | v2 / unified (`workflows/*.forge.yml`) |
| Secrets | `vault/` inside forge dir | OS store, only references in repo | v2 (never secrets in repo) |
| Reusable steps | `steps/` | `steps/local` | `actions/` (Fyleon Actions) |
| History | `runs/` | `logs/`, `reports/` | `state/` + `logs/` |
| Name | "GitHub Actions like" | not a copy | own format, own identity |
| Triggers | many | manual first | manual first, others per phase |
| Terminal levels | L1-L3 | Android reality section | built-in -> optional runtimes -> external shell |
| Editor engine | open question | open | keep own Flutter editor (already built); revisit if too slow on huge files |
| GitHub | clone/push + confirmations | full dashboards | v2 scope, phased (CS6-CS8) |

## 10. Master checklist (IDs; status updated every session)
Format: ID | requirement | Android | Desktop | target | status.
- CS-ED-01 multi-file editor tabs | yes | yes | local | **done (code, not compiled)**
- CS-ED-02 syntax/search/replace/undo | yes | later | local | **done (single file)**
- CS-ED-03 mobile key row + gestures | yes | n/a | local | partly (symbol bar)
- CS-ED-04 desktop shortcuts, split view | n/a | yes | local | todo
- CS-PRJ-01 project explorer | yes | yes | local | **done (code, not compiled)**
- CS-PV-01 web preview single page | yes | later (needs desktop WebView) | local | **done**
- CS-PV-02 multi-page site + console | yes | later | local | **done (code, not compiled)**
- CS-ZIP-01 ZIP list/extract | yes | yes | local | **done (viewer)**
- CS-ZIP-02 ZIP workspace edit + safe save | yes | yes | local | **done (code, not compiled)**
- CS-BUG-01 per-file Problems | yes | yes | local | **done (JSON/brackets/HTML/Python indent)**
- CS-BUG-02 project-wide reporter | yes | yes | local | **done (code, not compiled)**
- CS-TERM-01..03 terminal levels | partly | yes | local/remote | todo
- CS-GIT-01..05 local git, commit, push, conflicts | yes | yes | local+GitHub | todo
- CS-GH-01..20 GitHub Actions items of section 7 | yes | yes | GitHub | todo
- CS-FG-01..12 Forge: schema, validator, runner, limits, logs, cancel, retry, artifacts, secrets, templates | yes | yes | local | todo
- CS-FA-01..30 Fyleon Actions built-ins + user actions | yes | yes | local/GitHub | todo
- CS-BK-01..08 backup/restore/sync | yes | yes | local/GitHub | todo
- CS-AUTO-01 Automation Center (one UI, three engines clearly labelled) | yes | yes | both | todo
- CS-ADS-01 no banner while coding | yes | n/a | n/a | **done (test)**
- CS-ADS-02 large native + video | yes | n/a | n/a | **done (code, not compiled)**
- CS-UI-01 Features page + Code Studio entry | yes | yes | n/a | **done (code, not compiled)**
- CS-CI-01 build version input | yes | n/a | GitHub | **done (script tested, workflow not run yet)**
- CS-SEC-01 secret store, masked logs, confirmations | yes | yes | both | partly: secret store + redaction + GitHub confirmations done (not compiled); Forge secrets todo
- CS-LAZY-01 nothing starts at launch | yes | yes | both | rule for every phase
- CS-AI-01 optional local AI (off) | later | later | local | todo
- CS-EXT-01 extensions/themes | later | later | local | todo

## 11. Test and acceptance plan
Each phase adds real tests: pure-Dart unit tests (schema validator, action permissions, ZIP save atomicity with corrupt-input cases, GitHub client against recorded JSON responses, secret masking, confirmation rules), widget tests for the Features page, and CI (`flutter analyze`, `flutter test`, smoke test). Device checks are listed in HANDOVER for the owner. Release gate = spec v2 section 22.
Honest note: the chat sandbox has no Flutter SDK, so Dart code is only compiled by GitHub Actions; paste the log back.
