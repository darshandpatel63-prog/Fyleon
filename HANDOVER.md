# HANDOVER (read this first in every new chat)

Last updated: 2026-12-10, end of session 38 (Code Studio CS1: projects, explorer, tabs, search); before: session 37 (Code Studio plan, Features tab, larger native ads, build version box); before: end of session 36 (audio plan finished: Opus / FLAC, spectral denoise, de-click, LUFS, ducking, sleep after N songs, widget now playing, centre ad flag; 35 (BIG batch 4: music mix, limiter + spatial, soft song transitions, auto-save position, custom recording quality + mic choice, clean-up in Merge; 34 = waveform fix; 33 (BIG batch 3: voice clean-up DSP, spatial detection, post-export ad; 32 (BIG batch 2: Albums / Artists, queue, speed + pitch, skip silence, sleep fade, M3U, rename recordings, per-output EQ; 31 (BIG batch: merge / cut-out / split / WAV / extract audio, playlists, lyrics, my EQ presets, recorder free-space guard; 30 (M5b: recorder foreground service + recovery; 29 (repo cleaned, Device compatibility page, lock-screen cover; 28 (M4 first part: audio editor; 27 (M2 first part: media-database dates, Continue bar, A-B repeat; 26 = equalizer + capability contract on top of 25; 25 (Music v1 + Voice Recorder v1 + 4 home-screen widgets; 24 = Gallery finish: ads, Trash button in the viewer, date taken, Places; 23 = Gallery part 3 + build fix; 22 = Gallery part 2: editor undo/redo, compare, exposure/warmth/sharpen/vignette; 21 = Gallery v1 part 1: timeline, albums, EXIF info, clean share; 20 = GPS Camera + legal links + first-start agreement + Permissions page + splash credit; 19 = Format Packs page + signed downloads; 18 = formats; 17 = video v3.1; 16 = video v3; 15 ... 9 below). Older line: end of session 8 (owner feedback round: dock fix, viewers, Apps, Dash, background audio).

## Session 37: plan for Code Studio + Features page + ads + version input - code written, NOT compiled
Owner asked: (1) plan (`CODE_STUDIO_PLAN.md`, merges 2 specs + unified prompt: Forge, Fyleon Actions, GitHub Actions), (2) a new "Features" page where the red circle was (dock),
(3) no banner while writing code, (4) native ads bigger + video, (5) version box in the build workflow.
Done:
- `CODE_STUDIO_PLAN.md` = phases CS0-CS14, Forge layout `.fyleon/forge/workflows/*.forge.yml`, Actions design, backup design, conflict report, checklist.
- Dock now 4 tabs: Files | Recent | **Features** | Settings (Settings is tab index 3; `home_screen.dart`). `features/hub/features_hub_screen.dart` lists every real feature
  (Code Studio, Gallery, Videos, Music, Recorder, GPS Camera, Dash, Apps, Safe folder, Trash, Widgets, Formats, Packs, Themes, Permissions, Device). Add new features to `featureGroups`.
- `features/codestudio/code_studio_home.dart` = Code Studio entry with an HONEST status list (`studioItems`; only editor, preview, open file are ready).
- Banner: editor screens have no banner (test `session37_test.dart` enforces it for code files). Native ads: `native_ad_tile.dart` now template "medium" + video (muted), 300-400 dp; default `nativeEvery` 4 -> 6.
- `android.yml`: new input `app_version` (default 0.8.0). Empty/same = keep. Lower than pubspec = ignored with a warning. After a successful run the version is saved in pubspec.yaml; if secret `PUSH_TOKEN` exists the default shown in the form is rewritten to the last version (otherwise pubspec keeps it, the form default stays old). Scripts tested locally; workflow itself not run yet.
Next steps: owner commits `CODE_STUDIO_PLAN.md`, runs debug build, sends compile log. Then CS1 (project explorer + tabs). Check on device: Features tab, big native ad (Recent list, Features page), no banner in editor.

## Session 38: Code Studio CS1 = projects, explorer, tabs, search - code written, NOT compiled
Owner uploaded the repo after session 37 (my files were merged, no build log sent yet).
Done (all under `lib/features/codestudio/`):
- `core/project_tree.dart` (lazy folder listing, ignore list, editable-name rule), `core/open_tabs.dart` (pure tab state, max 8),
  `core/project_search.dart` (search only on tap, limits: 1.5 MB files, 200 hits, cancel), `core/project_store.dart` (recent projects in prefs).
- `folder_picker_screen.dart`: own folder chooser (no file_picker directory API used, because its API could not be verified offline). Needs all-files access on Android.
- `workspace_screen.dart`: explorer (drawer on phone, side panel >= 720 px), tabs, new file/folder, rename, delete = move to Fyleon Trash (confirm), search sheet, unsaved-changes guards. NO banner here (test enforces).
- `editor_screen.dart`: new optional params `embedded` (no back arrow, workspace handles leaving) and `onDirtyChanged`. Normal use of the editor is unchanged.
- `code_studio_home.dart`: Open project folder, recent projects, status list (Projects & tabs = ready). Interstitial (capped) only after the workspace closes.
- Tests: `test/session38_test.dart` (tree, tabs, search, recent list) - pure Dart, written but not run (no Dart SDK in chat).
Not done / honest: search result tap opens the file but does NOT jump to the line yet; renaming a file with unsaved changes is blocked; no split view / local history yet (CS2); desktop folders still missing.
Next steps: owner runs Android Build (debug), sends the compile log, then device test: Features > Code Studio > Open project folder > create file, edit in 2 tabs, save, rename, delete (check Trash), search. Then CS2 (editor upgrade) or CS3/CS4 by owner choice.

## Session 39: CS2 part 1 = local history + diff in the editor - code written, NOT compiled
Owner said "Done, start next" but sent no build log, so session 38 + 39 code are both still uncompiled. FIRST THING next time: ask for / read the compile log.
Done: `editor/local_history.dart` (last 20 saved versions per file in the app support folder `file_history/`, never inside the project, dedupe, prune),
`editor/line_diff.dart` (LCS line diff, prefix/suffix cut, 2000x2000 limit), `editor/history_sheet.dart` (list, diff view, restore into editor; user still taps Save),
editor menu item "Older versions"; a history error never blocks saving. Code Studio status list has "Older versions" = ready. Tests `test/session39_test.dart`.
Not done in CS2 yet: split view, desktop shortcuts, big-file mode, bracket matching, code folding, gesture cursor control. Next: owner build log -> fix errors -> then CS2 rest or CS4 (ZIP workspace).

## Session 40: CS2 finished (except code folding) - code written, NOT compiled
Owner will build after CS2 and test all phases together (sessions 38, 39, 40 are all uncompiled; if the build fails, fix errors first).
Done: `editor/caret_tools.dart` (matching bracket, caret moves; pure, expectations verified with a Python port), editor: drag cursor pad + arrow keys + "matching bracket" in the key row and menu,
Ctrl/Cmd shortcuts (S save, F find, G go to line, / comment, ] [ indent, B bracket, = - font size), big-file mode (`editorViewLimitBytes` = 4 MB: above 1.5 MB view-only without colours, above 300 KB no live checks),
workspace split view (wide >= 700 px: second open file beside the active one, button in the tab strip; all editors stay mounted via Stack + Offstage). Tests `test/session40_test.dart`.
Honest limits: bracket matching ignores strings/comments; no code folding (not done, Flutter TextField cannot fold lines without a custom editor); split view is not available on phone width; big file mode is view-only (no search-replace edits).
Next: owner builds + tests CS1+CS2 (checklist: project open, tabs, split on tablet/desktop width, shortcuts need a keyboard, big file > 1.5 MB opens read-only, Older versions, cursor pad drag). Then CS3 (Preview Studio) / CS4 (ZIP workspace) by owner choice, or all remaining phases in one go as owner prefers.

## Session 41: CS3 Preview Studio - code written, NOT compiled
Done: `preview/preview_support.dart` (console bridge script + injection, message parser, console buffer, url helpers, SPA route rule, page list, site version for live reload; pure, tested),
`local_server.dart` (serves the whole project as site root, injects bridge into HTML only in the response - files on disk unchanged, `/__fyleon_version` for live reload, optional SPA fallback to index.html, more MIME types),
`preview_screen.dart` (new `root` + `embedded` params; Console panel with error badge, copy/clear; Pages picker; auto-reload toggle; shows current path), editor Preview button now passes `previewRoot`,
workspace: Preview button (saved file) and, on wide screens, "Live preview beside the editor" (reloads after each save). Tests `test/session41_test.dart` (real loopback server tests, plain Dart).
Framework levels (honest): L1 static sites + ES modules + importmaps = works; L2 single-page apps with client-side routing (React/Vue/Svelte BUILT output with index.html) = works via SPA fallback; L3 anything needing Node/Vite dev server, npm install, TypeScript/JSX compile = NOT possible on the phone; build elsewhere (Forge on desktop / GitHub Actions) and preview the output folder.
Known limits: console buffers last 300 lines and clears at every page load; live reload polls every 1.2 s only while a preview is open; the script is injected only into .html/.htm; pages loaded from other origins are not touched; WebView preview still Android/iOS only (desktop with CS12).
Next: owner builds and tests CS1-CS3 together. Then CS4 (ZIP workspace).

## Session 42: CS4 ZIP virtual workspace - code written, NOT compiled
Done: `codestudio/zipws/zip_workspace.dart` (pure core: safe names, load snapshot with limits 80 MB / 200 MB / 20000 entries, refuses unsafe or duplicate entries instead of losing them,
in-memory edit: write/makeDir/delete/rename with validation, change summary, encode via `ZipEncoder`, `verifyZipBytes` re-decodes and compares every file, `saveZipInPlace` = temp file -> verify -> protected backup (app support folder `zip_backups/`) -> atomic rename, original untouched on any failure, `saveZipAs` refuses overwrite, `extractTo` safe join),
`zip_workspace_screen.dart` (browse folders, edit text files with the normal editor via ONE temp file, add file from phone, new file/folder, rename, delete with confirmation, save sheet: update same ZIP / save as new / extract to folder, leave guard). Entry points: archive viewer (Edit icon for .zip), Code Studio home "Open a ZIP", tapping a .zip in the project explorer.
Tests: `test/session42_test.dart` (real files on disk). RISK to check first in the build log: `ArchiveFile(name, size, bytes)` and `ZipEncoder().encode` were written to work with archive 3.x and 4.x but could not be compiled here.
Honest limits: only .zip (not APK/AAB/JAR: editing would break signatures); whole ZIP is held in memory (limits above); entry timestamps and file permissions of unchanged entries are not preserved (re-encoded); image/binary entries open in a read-only viewer; backup is always made when updating the same ZIP; encrypted ZIPs are not supported.
Next: CS5 (Bug Reporter) or owner's build feedback.

## Session 43: CS5 Bug Reporter - code written, NOT compiled
Done: `codestudio/bugs/project_scan.dart` (pure: `lintFile` = existing `lintText` + merge-conflict markers + YAML (tabs, duplicate keys, GitHub workflow needs on/jobs) + broken local links in HTML/CSS (warning);
`scanTexts`, `scanProjectOnDisk` (use with compute; skips ignored folders, binary, files > 400 KB, max 2000 files), `scanZipWorkspace` (checks the UNSAVED state of a ZIP)),
`bugs/problems_screen.dart` (report, errors-only filter, tap = open at the line). Workspace: bug icon in app bar, error/warning count badge per file and folder in the explorer (from the last check), tap opens the file and jumps to the line.
ZIP workspace: bug icon checks the ZIP content. Editor: new `goToLine` / `goToToken` params.
Tests `test/session43_test.dart` (YAML, links, conflict markers, report order, real folder scan, ZIP scan; expectations reasoned by hand, not run).
Honest limits: these are simple text checks, not compilers/analyzers (no Dart/JS/Java type checking). External analyzers (dart analyze, eslint) only once a terminal/runtime exists (CS11). Badges are from the last check and do not update while typing. Broken-link check ignores template syntax and SPA routes may give false warnings.
Next: owner build log for CS1-CS5, then CS6 (secure store + GitHub connect).

## Session 44: CS6 secure store + GitHub connect - code written, NOT compiled
Done: `core/security/secret_store.dart` (SecretStore, PlatformSecretStore = flutter_secure_storage, MemorySecretStore for tests, `redactSecrets`),
`codestudio/github/github_http.dart` (HTTPS only to github.com / api.github.com, timeouts), `github_auth.dart` (device flow client, permission presets, `fetchGitHubUser`, token helpers),
`github_connection.dart` (Riverpod notifier: connect / cancel / verify / disconnect; local data only at start), `github_connect_screen.dart` (setup help, permission choice, code screen, connected view, disconnect + revoke guide), `config/github.json` (Client ID field, empty).
Code Studio home: "Connect GitHub" button. New dependencies in pubspec.yaml: `flutter_secure_storage`, `url_launcher` (pubspec.lock not regenerated here; CI `pub get` must resolve them - if it fails, check these two first).
Tests `test/session44_test.dart` (fake HTTP: device flow, slow_down timing, expiry/cancel, 401 handling, host allow-list, token redaction, token only in secure store, revoked-token cleanup).
OWNER TODO to make it work: create a GitHub OAuth App (github.com > Settings > Developer settings > OAuth Apps), tick "Enable Device Flow", paste the Client ID into `config/github.json`, rebuild. Without it the screen shows these steps.
Honest limits: classic OAuth scopes only (repo = all repos); revoking on GitHub is manual (guide shown); real GitHub calls could not be tested in the chat; secure storage and url_launcher need a device test.
Next: CS7 (git + GitHub core: repo list, backup with preview, conflicts) once the owner confirms the build of CS1-CS6.

## Session 46: CS6-A GitHub App architecture (replaces the session 44 OAuth design) - code written, NOT compiled, NOT tested on GitHub
Owner decisions: GitHub App name Fyleon (slug fyleon, alternative `fyleon-code-studio`), Administration write = yes (Fyleon blocks repo delete in code), Homepage URL `https://dd-tech-labs-hub.vercel.app/products/Fyleon/index.html` (checked live), NO callback URL (device flow), web callback out of scope.
Owner rules: no fake claims; compile + test before "complete"; pubspec.lock is regenerated by CI (`android.yml` runs `flutter pub get` then commits generated files on a branch run: CHECK after the first run that `pubspec.lock` now contains `flutter_secure_storage`); GitHub-free features (Forge, local Actions) must keep working when disconnected.
Done: docs/GITHUB_APP_ARCHITECTURE.md (decision, matrix, capability map, exact registration values, checklist), docs/SECURITY_SECRETS_SETUP.md (inventory, secrets table, steps), `.gitignore` additions.
Code (all under `lib/features/codestudio/github/`): `github_http.dart` (generic verbs, network exception), `github_credentials.dart` (TokenGrant, one-record credentials, CredentialVault + legacy migration), `github_auth.dart` (config loader, DeviceFlowClient without scopes), `github_auth_manager.dart` (silent refresh, single-flight, rotation, recovery, reauth reasons),
`github_danger.dart` + `github_api.dart` (GitHubApi: refresh, 401 retry once, no blind write retry, permission hint, redaction, blocked/confirmed operations, user + installations), `github_connection.dart`, `github_connect_screen.dart` (installations, repository access, permissions in plain words, manage links). Removed: OAuth scope presets.
`config/github.json` now `clientId` + `appSlug`. Tests: `test/session44_test.dart` rewritten (41 cases, never run).
Credential audit result: only ANDROID_KEYSTORE_BASE64 / _PASSWORD / ANDROID_KEY_ALIAS / ANDROID_KEY_PASSWORD (release) and optional PUSH_TOKEN are GitHub secrets; Client ID + slug are public config; no backend, no client secret, no private key.
NOT done: CS6-B (compile, run tests, register App, real login, 8 h refresh test, personal + org repo creation test). CS7 Repositories/Git/backup, CS8 Actions, CS9 PRs + Issues, CS10 Releases + checks are NOT started. Phase numbers shifted: Forge CS11, Fyleon Actions CS12, terminal CS13, desktop CS14, toolkit CS15, hardening CS16.
Next: owner registers the App (docs section 8), pastes Client ID + slug into config/github.json, builds, sends compile log; then CS6-B on a real device; then CS7.

## Session 47: CS6-B partial evidence + CS7 repositories - code written, NOT compiled
Real-device evidence from the owner's screenshot (build of CS1-CS6-A): GitHub App login worked, "Connection works", installation read (personal account, "only the repositories you selected"), permission list shown. Not yet seen: 8-hour refresh, repo creation, any write. The screen showed a raw `repository_creation (write)` line: now has a plain text.
Done (all `lib/features/codestudio/github/`): `github_repos.dart` (list over installations with paging, create personal/org repo with lost-connection check, requireAccess hint, list/read/write file with sha + RemoteChanged, branches, ensureBranch, history, remoteTree, `commitFiles` = blobs -> tree on old tree -> commit on old head -> NON-forced ref update, `downloadAll`), `github_backup_plan.dart` (git blob sha, secret/generated exclusions, plan added/modified/unchanged/remote-only, limits 300 files / 25 MB file / 60 MB), `github_backup_scan.dart`, `github_errors.dart`, `github_repos_screen.dart` (list, search, create), `github_repo_screen.dart` (browse, edit file in the editor then commit with preview, new file, branch picker/new branch, history, upload project folder to a backup branch with preview, download to a new folder, open on github.com).
Danger rule refined: moving a branch ref is safe unless `force: true`. Tests `test/session47_test.dart` (27 cases, mocked GitHub, never run).
Honest limits: only repositories in the Fyleon installation are visible; uploads never delete remote files; no merge/conflict-resolution UI (a changed branch stops the upload: RemoteChanged); files over 1 MB are not opened for editing; download limit 300 files / 40 MB; create-repo for personal and org must still be tested on a real account.
How a user does the things (for the owner): create = GitHub screen > My repositories > New repository. Update code = open a file in the repo, edit, back, confirm commit; or Upload a project folder to a branch. Download = repo menu > Download. Other GitHub uses come in CS8 (Actions: run/monitor workflows), CS9 (pull requests, issues), CS10 (releases, checks).
Next: owner builds and tests CS7 on the phone (send the compile log if red); then CS8 Actions.

## Session 48: CS8 GitHub Actions - code written, NOT compiled
Done (`lib/features/codestudio/github/`): `github_http.dart` (new `download()`: follows GitHub's redirect BY HAND, token sent only to api.github.com, redirect only to `*.githubusercontent.com`, `*.blob.core.windows.net`, codeload; size cap), `github_api.dart` (`download` with silent refresh), `github_actions.dart` (models, `GitHubActionsService`: workflows, runs with filters, run, jobs + steps, job log (last 400 KB), cancel, re-run all / failed, enable / disable, dispatch with ref + inputs and lost-answer check (never started twice), artifacts + ZIP download; pure helpers `parseDispatchInputs` (verified on the real android.yml via a Python port), `hasWorkflowDispatch`, `extractLogErrors`, `describeFailure`),
`github_actions_screen.dart` (Workflows + Runs tabs, Run now form built from the workflow's inputs, view/edit workflow file then commit with warning, enable/disable, polls every 15 s only while a run is active and the screen is open), `github_run_screen.dart` (jobs/steps, logs with problem summary, Explain the failure (local, no AI), cancel, re-run, artifacts download to a chosen folder and open as ZIP workspace, polls every 8 s only while running). Entry: repo screen menu > GitHub Actions.
Tests `test/session48_test.dart` (17 cases, mocked GitHub + the real android.yml; never run). The fakes in session44/47 tests got a `download` method.
Honest limits: GitHub gives no run id after dispatch (Fyleon finds the newest manual run created after the start); logs of very old runs are gone on GitHub (message shown); artifacts up to 100 MB; deployments/environments info, workflow-run approval, secrets/variables management are NOT included; "validation errors" of a workflow file are shown only through the editor Problems panel (YAML checks) and the failed run, not through a GitHub API call.
Next: owner builds and tests CS7 + CS8 on the phone (dispatch the Android build from Fyleon, watch it, read the log). Then CS9 pull requests + issues.

## Session 49: CS9 pull requests and issues - code written, NOT compiled
Done (`lib/features/codestudio/github/`): `github_collab.dart` (models; `GitHubCollab`: issues list (pull requests filtered out), issue, create issue, update (title/body/state/labels), comments, add comment, labels, pulls list/detail, compare, create PR, update PR, files with patches, reviews, submit review, request reviewers, merge, checks; pure `parseUnifiedPatch`, `summarizeChecks`),
`github_collab_screen.dart` (Pull requests / Issues tabs, Open/Closed/All filter, new issue with labels, new PR: pick branches, compare first ("nothing new" stops), confirm), `github_thread_screen.dart` (details, labels, comments, edit, close/reopen with confirm, review, request review, merge dialog with method + typed `owner/repo`, changed files with coloured diff (max 400 lines per file), reviews, checks). Entry: repo screen menu > Pull requests and issues.
Safety: creating an issue / PR / comment after a lost answer is first looked up on GitHub (never posted twice); merge sends the head sha so GitHub refuses (409 -> RemoteChanged) if somebody pushed meanwhile, and a lost merge answer is checked (merged or not).
Tests `test/session49_test.dart` (19 cases, mocked GitHub, never run).
Honest limits: no conflict resolution UI; no inline review comments on single diff lines; no assignees / milestones editing; no GitHub Discussions or Projects; a user cannot approve his own PR (GitHub rule, message shown); draft PRs cannot be marked ready here.
Next: CS10 releases (list/create, upload + download assets, tags), checks/deployments/environments read-only. Owner should build CS7-CS9 and test on the phone first.

## Session 50: first real CI run of CS1-CS9 (run #87) - findings
Owner screenshots of the Actions run "Android Build #87": the project COMPILED and `flutter test` ran: "593 tests passed, 9 failed" (Test step is `continue-on-error`, names of the 9 not seen yet). The APK build step then failed with Gradle "Received status code 429 Too Many Requests" from plugins.gradle.org / repo.maven.apache.org while resolving `kotlin-gradle-plugins-bom:2.2.20` - a temporary download limit on the GitHub runner, NOT a code error.
`pubspec.lock` now contains `flutter_secure_storage` (CI regenerated it). `config/github.json` has the real public Client ID and appSlug `fyleon`.
Done: `android.yml` - (1) Test step now writes a "Failed tests (names)" + "Why they failed" block into the run's Summary page; (2) Gradle downloads are cached (`actions/cache`); (3) the three `flutter build` commands retry up to 3 times with a 60/120 s wait.
Next: owner re-runs the build, then sends the failing test names (Summary page of the run, or the end of the Test step log). Fix those 9 tests (or the code they find). Then real-account checks of CS7-CS9, then CS10.

## Session 51: CS10 releases + checks/deployments - code written, NOT compiled
Done (`lib/features/codestudio/github/`): `github_http.dart` (new `upload()` for raw bytes; `uploads.github.com` added to the allowed hosts), `github_api.dart` (`upload()` with silent refresh, never repeated after a lost answer; `download(accept:)`), `github_releases.dart` (list, byTag, create with tag validity + "tag already has a release" check + lost-answer lookup, uploadAsset with lost-answer check by name+size, downloadAsset (octet-stream, 100 MB), tags, deployments with latest state, environments; pure `guessContentType`, `isValidTagName`), `github_releases_screen.dart` (Releases: list, new release dialog (draft by default) + confirm, upload a file, download a file; Status: checks of the branch head, deployments, environments, read-only). Entry: repo menu > Releases / Checks and deployments.
Tests `test/session51_test.dart` (15 cases). The fakes in session44/47/48/49 tests got an `upload` method.
Delete of a release or a file is NOT offered (DELETE is typed-confirmation in the guard; no UI).
STILL OPEN from session 50: the 9 failing tests of run #87 are unknown. Re-run the build, then read the Summary page (Failed tests). Fix them FIRST before more features.
Honest limits: uploads up to 100 MB (whole file in memory); no release editing (title/notes) after creation; no asset delete; no deployment creation; environments list may need extra permission (shown as "Not available").

## Session 52: CS11 Fyleon Forge v1 + local Fyleon Actions (CS12 part) - code written, NOT compiled
Still open from run #87: the 9 failing tests (names unknown until the owner reads the Summary page of a re-run). FIX THEM FIRST when the list arrives.
Done (`lib/features/codestudio/forge/`): `forge_model.dart` (schema pieces + issues), `forge_expr.dart` (`${{ }}` interpolation + conditions, no code execution), `forge_parser.dart` (uses the `yaml` package: validates schema, unknown keys, actions, step uses/run, inputs references, secrets refused, needs + cycles, write actions need workspace: read-write; shell step and unsupported trigger = warnings; `jobOrder`), `forge_actions.dart` (6 local actions: zip-create, zip-validate, backup-local, checksum, validate-json, file-copy; `resolveInside` sandbox; secrets / generated folders never packed; atomic writes), `forge_runner.dart` (inputs check, job order, if / needs / continue-on-error, per-step timeout, workflow time limit, cancel between steps, shell via `ShellExecutor` = desktop only, log file with token redaction, keep 20 logs), `forge_templates.dart` (5 templates, saved without overwriting; folders only created on save), `forge_screen.dart` (workflow list with validity, issues sheet, run dialog with permissions + shell commands + inputs, live run screen with cancel, history, list of ready-made steps). Entry: workspace app bar bolt icon. Reference: `docs/FORGE.md`.
`pubspec.yaml`: `yaml` added as a direct dependency (it was already in the lock as transitive).
Tests `test/session52_test.dart` (29 cases, real temp folders, never run). Expected numbers (SHA-256 of "hello", template validity) were checked with Python.
Honest limits: no network / GitHub / secrets in Forge yet; a running action cannot be killed mid-step; shell steps untested on desktop; GitHub-connected Fyleon Actions, user-made actions, schedules and retries are not built. The Android build template is for desktops (on a phone use GitHub Actions).
Next: owner builds; send the 9 failing test names; then CS13 terminal or GitHub-connected actions, as the owner chooses.

## Session 53: build #89 result + the 10 failing tests fixed - code changed, NOT yet re-run
GOOD NEWS from the owner's screenshots (build #89): the debug APK was BUILT ("Fyleon 0.8.0 (build 89): debug"), so everything compiles, including all screens (GitHub, Forge, workspace). `flutter test`: 636 run, 10 failed. Failing list (from the Summary page) and causes:
1. `session47` "files read decodes base64", `session49` "compare" -> REAL BUG: `Uri.https(host, path)` encodes the "%" a second time (`my%20file` -> `my%2520file`, `feature%2Fx` -> `feature%252Fx`), so files with spaces / branches with "/" would have failed on GitHub. Fixed in `github_api.dart` (`_url()` parses the address instead; used by request / upload / download). New test "addresses are encoded exactly once".
2. `session48` (2) and `session49` (3): the TEST helper `ok()` cast `{}` (a `Map<dynamic,dynamic>`) to `Map<String,dynamic>`. Fixed in the helpers (also 47, 51).
3. `session52` zip-validate: REAL BUG: `ZipDecoder` returns an EMPTY archive for a non-ZIP file, so a damaged / fake .zip opened as an empty ZIP and saving would have replaced it with an empty ZIP. `loadZipSnapshot` now refuses files without the "PK" signature (and unreadable non-empty ones). Test added in session42.
4. `session44` hygiene: Dart RegExp has no inline `(?i)`; now `caseSensitive: false`.
5. `repo_clean_test`: `.dart_tool` and `.flutter-plugins-dependencies` are generated by `flutter pub get` (ignored by the test now); `docs` is now Fyleon's own folder (removed from `tool/foreign_paths.txt`, so the "Remove foreign files" workflow will NOT delete it).
UPDATE after the re-run: only 1 test was left (session47 "files read decodes base64": its log expectation still had the old, wrongly decoded address; fixed to `my%20file.txt`). Expected now: 0 failing tests.
Next: owner commits this zip and re-runs. Then real-device checks of CS7-CS10 and Forge; then CS13 terminal / GitHub-connected Fyleon Actions.

## Session 54: owner's first real-device test of CS1-CS11 (screenshots) - two fixes
Report from the phone: everything else works ("baaki done chhe"). Two things:
1. Editor menu > Go to line showed a red error screen in the DEBUG app: `'_dependents.isEmpty': is not true` (framework.dart 6281). Cause: `controller.dispose()` right after `await showDialog(...)` while the dialog is still closing. Fixed with `disposeLater()` (`lib/shared/utils/dispose_later.dart`) in 4 places: editor `_goToLine`, GPS camera `stamp_editor_sheet.dart` (save design), Safe folder PIN dialogs (enter PIN and create PIN). Regression test `test/session53_test.dart` scans lib/ for the pattern.
2. The "Status" list on the Code Studio page (with green ticks and "Coming") is now shown in debug builds only (`kDebugMode`); release builds do not show it.
Next: re-run build; continue real-device checks (GitHub repos / Actions / PR / releases / Forge) and then CS13 terminal or GitHub-connected Fyleon Actions.

## Session 55: Terminal (CS13) + GitHub-connected Fyleon Actions (CS12b) - code written, NOT compiled
Owner asked for both together. Build #89 had compiled everything before this session; the new code is untested on CI.
Terminal (`lib/features/codestudio/terminal/`): `terminal_parse.dart` (quote-aware splitting, shell-syntax detection, wildcard match, dangerous-command list), `terminal_engine.dart` (`TerminalSession`: 22 built-in commands in Dart, sandbox inside the project, `rm` -> Fyleon Trash after a question, cp/mv ask before replacing, grep/find/tree/wc/sha256sum, honest "command not found", pipes refused with a message, optional real shell via `ShellExecutor` with dangerous-command confirmation, `sys <cmd>`), `terminal_screen.dart` (scrollback, history up/down, quick keys, Stop, menu: real system commands (asks), clear, copy). Entry: workspace app bar terminal icon. Docs: `docs/TERMINAL.md`. Tests `test/session55_test.dart` (15 cases).
GitHub actions in Forge: `forge/forge_github.dart` (7 actions: github-backup, github-trigger-workflow, github-run-result (waits, cancel, timeout), github-download-artifact, github-repo-status, github-create-release, github-create-issue), `ForgeGitHub` interface in `forge_actions.dart`, real implementation `github/github_forge_bridge.dart` (uses the already tested services), `forgeGitHubProvider`. Parser: github permission rules (write / read), `github-download-artifact` also needs workspace read-write. Runner: re-checks the permission level, requires a connected account and the Run-dialog confirmation for write steps, marks steps `remote` (GITHUB) in the log and report, `sleep` injectable. Forge screen: Run dialog lists every GitHub step (reads / CHANGES + repo) and says if GitHub is not connected; run screen shows step chips local / GITHUB. 2 new templates (Backup to GitHub, Build Android on GitHub). Tests `test/session56_test.dart` (15 cases incl. the real bridge with a mocked GitHub).
Honest limits: real desktop shell untested; Android system shell has no git/python; Termux not built; no create-PR action, no restore from GitHub, no user-made actions; a GitHub wait is bounded by the step timeout (set resources.timeout_minutes). Nothing was run against real GitHub from Forge yet.
Next: owner builds (watch the Summary page for failing tests), then real-device test: terminal (ls, cd, rm -> Trash, help), Forge "Backup to GitHub" on a test repo, "Build Android on GitHub" with debug.

## Rules for the next session
0. **Owner wants BIG updates**: several features per session, not one small thing (he has worked on this project for many days). Group 5-7 related items, build them all, then one ZIP. Quality rule stays: re-read the new code against real repo symbols before zipping.
1. Read this file, then ROADMAP.md. Continue from "Next steps". Do NOT restart or re-plan.
2. Reply to the owner in Gujlish (Gujarati in English letters), simple and short.
3. At the end: update this file and give the owner the full updated ZIP.
4. Be honest: Claude's chat sandbox has NO Flutter/Dart SDK and no internet. Code is written but was
   never compiled in chat. Compile errors are found by GitHub Actions; the owner pastes the log back.

## Current status: Phase 1, Android first
**Written (session 1) but NOT yet compiled or run anywhere:**
- Project skeleton (Flutter, features/ core/ shared/), package id `com.fyleon.app`
- Animated splash, home with Files tab (recent files), list view + grid view, sort (9 options),
  filter chips, search, settings, themes (3 free + 6 premium via rewarded ad)
- Viewers: PDF (pdfrx), EPUB (own parser, chapter per page, TOC, font/spacing/theme),
  text + code with syntax highlighting, images (zoom), ZIP/JAR/APK/AAB/TAR listing,
  DOCX/XLSX/PPTX basic text/table preview, "unsupported" screen with "Try as text"
- AdMob: banner, interstitial, rewarded (Google TEST ids by default), EU consent (UMP),
  frequency caps from remote settings; ads never delay opening a file
- Optional Browse tab (all-files access) behind `features.allFilesAccess` in config (default OFF)
- GitHub Actions `android.yml`: creates `android/` on first run, patches it (`tool/patch_android.py`),
  makes icons + native splash, commits generated files back to the branch, builds APK + AAB,
  signs if secrets exist, uploads artifacts, creates a DRAFT release (manual run or `v*` tag)
- Icon: `assets/icon/*` (generated by `tool/make_icons.py`), 11 docs

**Tested for real in chat:** icon generation, `tool/patch_android.py` (on a fake android project), YAML syntax.
**Not tested:** everything Dart/Flutter. Expect a few compile errors on the first CI run.

## Session 2 log (first CI runs)
- Run #4: all steps OK up to "Build APK". Analyze + tests passed. The only compile errors came from
  `pdfrx_engine 0.4.1` (Dart 3.13 rejects it). FIX: `pdfrx >=2.6.5` (needs Flutter 3.47 / Dart 3.13). No error was
  reported in our own Dart code, which is a good sign.
- Run #5: duplicate queued run tried to commit `android/` again -> push rejected. FIX in android.yml: sync with
  branch tip first + push retry.
- Run #8: build got to Gradle, then FAILED: `:flutter_native_splash:checkReleaseAarMetadata` (module compiled against
  android-31, androidx needs 34+). FIX: removed `flutter_launcher_icons` + `flutter_native_splash` from dev_dependencies
  (generated icon/splash files are already committed in android/). android.yml only adds them temporarily when it
  creates android/. Other plugins may show the same kind of error; send the log if so.
- (Run #8 first attempt had been cancelled by the runner/user: `exit code 143`; re-run was fine.)
- `archive` constraint widened to `<5.0.0`; code uses `archiveFileBytes()` (works with archive 3.x and 4.x).
- Possible next failure: `flutter pub get` conflict message (if some package needs different versions). Send the log.
- `.github/workflows/*` from a ZIP is only imported by import-zip.yml if repo secret `PUSH_TOKEN` exists;
  otherwise edit android.yml on github.com by hand.

## Session 3: app crashes at launch (APK b13)
- Build is green (APK+AAB). On the owner's phone the app closes instantly: recording shows the launcher
  open animation, then it collapses. Window never appears -> native/process-start crash, no Dart UI.
- Checked in the APK: AdMob APPLICATION_ID present (test id), arm64 libs present and 16KB aligned, assets present.
- No device log available. Added `.github/workflows/smoke-test.yml` + `tool/smoke_test.sh`: builds an x86_64 release APK,
  runs it in an emulator, uploads logcat + screenshots (artifact `smoke-output`, also in the job summary).
  The workflow file must be created by hand on github.com (or PUSH_TOKEN import).
- main.dart now has runZonedGuarded + a visible StartupErrorApp (so Dart-level startup errors are shown, not hidden).
- SMOKE TEST RESULT (emulator, Android 14): REPRODUCED the crash. Cause:
  `java.lang.RuntimeException: Unable to get provider androidx.startup.InitializationProvider ...
   Failed to create an instance of androidx.work.impl.WorkDatabase` = R8 removed the reflective constructor of
  Room's WorkDatabase_Impl (WorkManager is pulled in by the AdMob SDK). The process dies before any UI.
- FIX (session 3): `tool/patch_android.py` now (a) writes `android/app/proguard-rules.pro` with keep rules and references
  it in the release build type, (b) writes `shrink=false` to `android/gradle.properties` (R8 off, same as `--no-shrink`)
  because `config/fyleon_config.json` has `"build": {"shrinkCode": false}`. APK gets a bit bigger; that is fine for now.
- TODO later: set `shrinkCode` to true, run the Android Smoke Test; only keep it on if the app still starts.
- Run #19 FAILED at Gradle configuration: `getDefaultProguardFile('proguard-android.txt') is no longer supported
  (AGP 9)`. The line injected by patch_android.py was committed into android/app/build.gradle.kts. FIX: the script now
  uses `proguard-android-optimize.txt` and also repairs the old line already committed. Tested on the owner's real
  android/ folder (Fyleon-main.zip).
- Environment note: the template has `android.newDsl=false` and `android.builtInKotlin=false` (AGP 9 migration flags).
- analysis_options.yaml in the owner's repo has an extra `exclude: build/**, android/**` - kept in the ZIP.
- NEXT: owner uploads ZIP, runs "Android Build" (and optionally "Android Smoke Test"), installs the new APK.
- WARNING: importing the ZIP overwrites `config/fyleon_config.json`. Once the owner has filled real AdMob ids there,
  do NOT ship that file in a ZIP again (or merge by hand).

## Session 4: new product direction + features (code written, NOT compiled yet)
Owner confirmed: the app starts now (APK b19+). New vision: **Fyleon = a full file manager + creator + code workspace**
(like GitHub/VS Code on the phone) that also opens every format. See ROADMAP.md "Product vision v2".
Added this session (all untested, first CI run may show compile errors):
- `allFilesAccess` default ON (optional permission asked in the Files tab; "Not now" falls back to the picker).
- File manager: new folder / new file (templates) / new web project, rename, copy, cut/move, paste, delete, details
  (`files/data/file_ops.dart`, `files/presentation/file_manager_actions.dart`). Long-press any item.
- Code editor (`features/editor/`): syntax colors while typing (highlight pkg), line numbers, undo/redo, save,
  symbol bar, auto indent, Edit button in the text viewer, unsaved-changes prompt. Limit 1.5 MB.
- Web preview (`features/preview/`): local server on 127.0.0.1 + WebView; HTML/SVG/Markdown; Phone/Tablet/Desktop
  views; works with relative CSS/JS/images and shows UNSAVED editor text. Needs `network_security_config` (patched by
  tool/patch_android.py). Android/iOS only for now (no desktop WebView yet).
- EPUB reader rewritten: real pages that fit the screen (no scrolling), page-turn 3D flip animation, drag or tap
  left/right edges, page slider, TOC, text size/spacing/themes. Text selection is not available in this mode yet.
- PowerPoint: new renderer draws slides (positions, fills, borders, text sizes/colors, bullets, pictures, tables,
  master/layout decorations). Approximate: charts, SmartArt, animations, gradients/pictures as backgrounds are missing.
- New deps: webview_flutter, markdown, highlight.
- Honest limits: Flutter/Android/Java apps cannot be RUN inside Fyleon. Web projects can be previewed; app projects can
  be written and built with GitHub Actions.

## Session 5
- Build #26 failed: `TextInputFormatter` not found in editor/highlighting_controller.dart (missing
  `import 'package:flutter/services.dart'`). FIXED (also added to file_manager_actions.dart).
- Owner: "not every PDF opens". Cause unknown (no error text was shown). `pdf_viewer.dart` now opens the document
  itself (`PdfDocument.openFile`) with a password prompt and shows a clear error + technical details (selectable) +
  "Try again". NEXT: owner sends a screenshot of the error for a PDF that fails -> fix the real cause.
  Suspects: password-protected PDFs, damaged PDFs, very large PDFs, PDFium limits.

- Build #29: `flutter analyze` showed ONE error: `PdfViewer.document` does not exist in pdfrx 2.6 ->
  now `PdfViewer(PdfDocumentRefDirect(doc))`. All other new code (editor, preview, EPUB pagination, PPTX, file manager)
  passed the analyzer. Also removed the unused/unnecessary imports and an unused field.

## Session 6 (Google-Files-style home + more) - code written, NOT compiled yet
Owner tested build with all-files access: Files tab only showed 7 shortcut cards. New design (like Google Files):
- Files tab home (`files_home.dart`): Recent carousel (newest media/docs from a one-time storage scan), Categories
  (Downloads, Images, Videos, Audio, Documents, APKs & archives with sizes), Collections (Starred, Favorites, Safe folder,
  Trash), All storage (free/total via native StatFs). `storage_scan.dart` walks the storage in an isolate (skips hidden
  folders and Android/). Pull to refresh.
- Tabs are now Files | Recent (opened with Fyleon) | Settings.
- Trash/recycle bin: delete = confirm dialog, then MOVE to hidden `<volume>/.FyleonTrash/<id>/` with meta.json; Undo
  snackbar; restore / delete forever / empty; auto purge after 30 days (`trash_service.dart`, `trash_screen.dart`).
- Starred + Favorites ("like" = heart) collections (SharedPreferences path sets). Item menu: Open, Edit, Preview, Star,
  Favorite, Rename, Copy, Move, Move to Safe folder, Move to Trash, Details.
- Safe folder (`safe_folder_screen.dart`, `safe_service.dart`): PIN (salted SHA-256 in prefs), files live in the app's
  private dir (path_provider). Forgot PIN = erase folder. NOT encrypted at rest yet; deleted on uninstall (UI says so).
  Biometric unlock will come with AI Vault (local_auth needs FlutterFragmentActivity).
- Audio + video player (`media_player_screen.dart`, video_player plugin): MP3/M4A/FLAC/WAV/MP4/MKV/WEBM, seek, 10s skip, speed.
- "Open with / Share / Send to": manifest intent filters (VIEW/SEND/SEND_MULTIPLE, any type) + native MainActivity.kt copy
  (tool/templates/MainActivity.kt, copied by tool/patch_android.py) copies the content:// file to cache and Flutter opens it
  (`native_bridge.dart`, handled in `home_screen.dart`). "Save to / Download in" (DocumentsProvider) is NOT done.
- NOT done (honest): installed apps list (needs QUERY_ALL_PACKAGES = Play restricted, or native code); Android/data of other
  apps is blocked by Android 11+ for every app.
- New deps: video_player, path_provider, crypto.

## Session 7 (owner tested build #~34: fixes + many features; code written, NOT compiled)
Owner feedback and what was done:
- Bottom content hidden behind Android nav buttons (media controls, images, EPUB, lists) -> `BottomSafe` + `bottomInset()`
  (`shared/widgets/bottom_safe.dart`) used in all viewers/lists.
- EPUB text cut at the bottom of the page: cause = display style differed from the TextPainter used for paging (system
  "Bold text" setting + theme letter spacing). Fixed with `TextStyle(inherit: false, letterSpacing: 0)` + 6px safety.
- "Scanned/image PDFs don't open": a file named "1 to 50" (no extension, 24.8 MB) showed "cannot preview". Now
  `viewer/sniff.dart` reads the first bytes (magic numbers) and opens it as PDF/image/audio/video/Office/EPUB/APK/text.
  Office/EPUB parsers also decide by content. If a real PDF still fails, the PDF screen prints the technical error (ask for it).
- ZIP: real folder navigation (breadcrumb, up button, back key), tap a file -> extracted to cache and opened in its viewer
  (code, images, PDF...), "Extract all" next to the archive (zip-slip protected). TAR/TGZ too.
- APK: tapping opens `apk_screen.dart`: Install (native installer via FileProvider + REQUEST_INSTALL_PACKAGES, asks
  "install unknown apps" permission first), Scan with Play Protect (opens the Play Protect screen), Unpack/browse, SHA-256.
  Long-press menu also has Install and "Unpack / browse contents".
- Every item has a three-dots button (list: trailing, grid: top-right) = same menu as long-press. Grid has S/M/L size options above it.
- Native ads (AdMob template "small") after every 4 items (remote: nativeEvery / nativeMax / native), in list and grid, on the
  Files home and in Settings. Hidden until loaded. Test native ids in app_config; real id goes in config (`native`).
- Editor (SPCK/GitHub-like): find & replace, comment/uncomment (language aware: // # -- <!-- --> /* */), indent/outdent,
  go to line, word + snippet suggestions, color swatches next to line numbers + color chips for the caret line, Problems panel
  (JSON, bracket balance, HTML/XML tags, Python indentation) with tap-to-jump and a badge, Python indentation tip,
  auto-indent 4 spaces for Python. NOT done: git (clone/commit/push), multi-file tabs, terminal, FTP.
- Sample files: Settings > "Create sample files" writes `Fyleon Samples/` (PDF, no-extension PDF, EPUB, DOCX, XLSX, PPTX, ZIP, PNG,
  WAV, SVG, code, intentionally broken py/json/html for the Problems panel, web project). No MP4/APK (cannot be generated).
- UI: floating pill dock (phone) / NavigationRail (tablet, desktop, foldable), storage ring hero, gradient category tiles with
  staggered entrance + Hero icon, scale/fade page transitions with the previous page receding.
- Tests added: `code_tools_test.dart` (comments, indent, colors, suggestions, lint, ad slots), `trash_scan_test.dart`.

- Build #36: analyzer error `editor_screen.dart:285` ('num' cannot be assigned to 'int' in _jumpToLine) -> fixed with plain int math. Only 1 real error; the rest were lint infos.

## Session 8 (owner feedback round of 2026-11-10; code written, NOT compiled - run CI first!)
Owner screenshots/video: (1) Fyleon dock + banner hide behind the Android nav buttons, (2) wants "See all" on Recent,
(3) swipe between neighbouring pictures, (4) top bar + bottom pill in viewers like Google Files, customisable,
(5) PDF/PPTX: all pages in one scroll with a "3/52" page pill, (6) Apps screen (video), cache sizes + clear cache,
(7) audio + video in the background, (8) file sharing (Wi-Fi/hotspot/QR/code, many devices), (9) ideas from other file managers.
Done:
- **Dock fix**: `home_screen.dart` bottomNavigationBar is wrapped in `SafeArea(top:false)` (cause: Android 15 edge-to-edge).
  Same SafeArea + `BannerAdWidget` on the new Apps and Dash screens.
- **Recent > See all**: `recent_all_screen.dart`; `storage_scan.dart` now also returns `recentAll` (300 newest).
- **Image viewer rewrite** (`image_viewer.dart`): PageView over the pictures of the same folder (sorted like the owner's Sort),
  pinch/double-tap zoom (paging is locked while zoomed), tap hides bars, gradient top bar (back, name, "3 of 52"),
  floating gradient pill at the bottom. `file_neighbors.dart` = sibling loading + prev/next for other viewers.
- **Customisable viewer toolbar**: `viewer_prefs.dart` (pure logic, tested) + `viewer_chrome.dart` (`ViewerActions` for the top bar,
  `ViewerPill`, shared `runViewerAction`) + Settings > "Viewer toolbar" (`settings/viewer_toolbar_screen.dart`): for every action
  (Star, Favorite/heart, Share, Edit, Details, Open with, Previous/Next file) choose Top bar / Menu / Bottom pill / Hidden + how many
  icons fit on the top bar. Used in image, PDF, PPTX, Word/Excel, text/code and media viewers. NOT yet in EPUB and archive viewers.
- **Photo editor** (`image_editor_screen.dart`, `image` package, runs in isolates): crop presets + zoom + move, rotate, flip/mirror,
  6 filters, brightness/contrast/colour; save as copy or replace (JPG/PNG). Pure math `cropRect()` + `applyEdits()` are unit tested.
  NOT done: free-hand crop handles, text/stickers, HEIC/GIF editing, the "lens" (search from image) button of Google Files.
- **PDF**: `PageIndicatorPill` ("3/52", up/down buttons, tap the number to jump) over the continuous pdfrx view.
- **PPTX**: default is now ALL slides one below the other (fixed item extent) + the same pill; toggle button = slide show.
- **Apps screen** (`features/apps/`): tabs Installed / System / Install files (APKs), chips Large (>=100 MB), Unused (30+ days, needs
  Usage access), Games; sort (size, name, last used, cache); search; multi-select with selected cache + size totals; per-app sheet
  (open, App info, clear cache, Save APK backup to Download/Fyleon/Apps, Share APK, Uninstall).
  Native part in `tool/templates/MainActivity.kt`: `listApps`, `appIcon`, `appStats` (StorageStatsManager, needs the user to allow
  "Usage access"), `openAppInfo`, `uninstallApp`, `launchApp`, `extractApk`, `clearAllCache`.
  **HONEST: Android does not let any normal app clear OTHER apps' cache silently.** What we do instead:
  (a) "Clear cache" menu: Selected apps / All my apps (no system apps) / All apps with system apps = guided queue
  (`app_queue_screen.dart`): opens each app's Android info page, owner taps Storage > Clear cache, Back; Fyleon re-measures,
  shows freed space and opens the next app; (b) "All at once (Android dialog)" = `StorageManager.ACTION_CLEAR_APP_CACHE`
  (Android 11+, needs All files access) - clears only EXTERNAL cache folders of all apps (not internal cache), confirmed by the system dialog;
  (c) Fyleon's own cache (real, instant). Without Usage access sizes are APK-size only and no cache sizes are shown.
  The app list uses a `<queries>` launcher intent (no QUERY_ALL_PACKAGES); set `"features": {"queryAllPackages": true}` in the
  config to also add that Play-restricted permission (needs a Play declaration; file managers are an allowed use case).
- **Background audio/video**: `just_audio` + `just_audio_background` (`audio_engine.dart`; MainActivity now extends
  `AudioServiceActivity`; manifest service/receiver + FOREGROUND_SERVICE(_MEDIA_PLAYBACK), WAKE_LOCK, POST_NOTIFICATIONS are added by
  `patch_android.py`). Audio files play through it (notification + lock-screen controls). Video: button "Audio only" hands the sound to
  the audio engine; and when the app is left (lifecycle inactive/paused) a playing video is handed over automatically and taken back
  on return. Switch in Settings > Media. `main()` calls `AudioEngine.initBackground()` inside try/catch (a failure never blocks startup).
  UNTESTED on a phone: Android 12+ may refuse to START the foreground service after the app is already in the background; the manual
  "Audio only" button is the reliable path.
- **Fyleon Dash** (name of the file sharing feature, constant `dashName` in `dash_state.dart`) - `features/dash/`:
  Wi-Fi / hotspot transfer, no internet needed. Sender = TCP server + UDP broadcast beacon (port 41414); receivers see nearby
  senders, OR scan the QR code (`fyleon://dash?h=ips&p=port&c=code&n=name`), OR type the 5-7 digit code (found through the code hash in
  the beacon). QR/code = auto-accept, picking from the list = sender taps Accept. Many receivers at once; progress per receiver on the
  sender, speed + per-file progress on the receiver, files saved to Download/Fyleon. Own protocol over plain TCP sockets
  (not HTTP, because Android blocks cleartext HTTP to unknown hosts). Wrong-code rate limit, safe file names, flush-before-close.
  Ads: banner on every Dash screen + native ad after every 3 files (remote key `ads.dashNativeEvery`, default 3).
  Entry points: Files home card, Settings > Tools, file menu "Send with Dash". `test/session8_test.dart` has a LOOPBACK transfer test.
  NOT done (honest): Bluetooth / Wi-Fi Direct / Nearby Connections for "no common network" (see next steps), encryption (data is plain TCP;
  SECURITY.md), resume of broken downloads, multi-select picker inside Dash (single picker + Recent/Starred/Newest lists instead:
  file_picker 13 multi-select API was not verified), iOS discovery untested.
- New deps: image (was transitive), just_audio, just_audio_background, qr_flutter, mobile_scanner. `pubspec.lock` will change on CI.
- `patch_android.py`: new permissions (ACCESS_WIFI_STATE, CHANGE_WIFI_MULTICAST_STATE, WAKE_LOCK, FOREGROUND_SERVICE*, POST_NOTIFICATIONS,
  REQUEST_DELETE_PACKAGES, PACKAGE_USAGE_STATS with tools:ignore), camera features required=false, launcher `<queries>`, audio service.
  Tested on the real android/ folder twice (idempotent, XML well-formed).
- Tests: `test/session8_test.dart` (toolbar layout, crop math, rotate/crop with the image package, apps filter, Dash helpers, loopback
  transfer incl. wrong code and accept flow). `flutter test` runs BEFORE the build in CI: if one of these fails, send the log.
- Other file managers (from general knowledge, not freshly researched): see FEATURES.md "Ideas taken from other file managers".

## Session 36: the rest of the audio plan in ONE go (code written, NOT compiled)
Owner: "finish the remaining audio work today, all at once". Everything that is possible without a big architecture change was done; the two things that are NOT done are explained in MUSIC_PLAN.md ("What is NOT done and why"): MP3 output (no Android encoder, LGPL library = licence decision) and real two-song crossfade (needs our own Media3 service instead of just_audio_background).
1. **`tool/templates/AudioEditor.kt` was rebuilt** (1280 lines): `exportSegments(..., fx, bed, lufsTarget, ...)` now calls `runJob(...)` once (or twice for loudness). New private classes: `SpectralDenoise` + `Fft1024` (FFT / minimum-statistics noise reduction), `VoiceFx` v2 (de-click, denoise block stage + `flush()`, gate, EQ, compressor, limiter), `LoudnessMeter` (BS.1770-4), `NullSink`, `EncoderWriter` base + `MuxWriter` (AAC m4a / Opus ogg through MediaMuxer) + `FlacWriter` (header from the encoder + frames), ducking inside `emitProcessed`, `availableFormats()`, `lastInfo`. DSP was prototyped and measured in Python first (denoise, FFT vs numpy, loudness vs a 1 kHz reference).
2. `MainActivity.kt`: `lufs` argument, `info` in the result, `exportFormats`, `widgetNowPlaying`. `FyleonShortcutWidgets.kt`: `MusicWidget.setNowPlaying` + `subtitleText` (the small line shows the song that plays). `AudioEngine.enableWidgetUpdates()` sends the title (debounced).
3. Dart: `ExportFormat` now m4a / opus / flac / wav (+ `offeredFormats`, `bitratesFor`, `defaultBitrateFor`, estimates), `EnhanceSettings` + `denoise` / `declick`, `LoudnessChoice` list, `BedMusic.duck`, new shared widgets in `lib/features/editor/export_options.dart` (`FormatOptions`, `DenoiseOptions`, `LoudnessOptions`) used by the editor AND the merge screen; editor card "Lower the music while the voice speaks"; result screens show the loudness info; `AudioEngine.sleepAfterSongs(n)` + menu "Stop after 2 / 3 / 5 songs"; remote `ads.musicCenterNative` (default OFF) with `_CenterAdOrArt` in the player.
- Tests: `test/session36_test.dart` (formats, offered list, bit rates, estimates, denoise levels + maps, loudness choices, ducking, sleep notes, widget text, centre-ad switch, file-level checks of the new native classes and wiring). Static audit scripts re-run: same 9 known false alarms, no missing imports / members.
- Honest limits: loudness is accurate to about 0.3 LU (RBJ-based K-weighting); denoise is steady-noise reduction (fan / hiss), it cannot remove speech-like noise; FLAC / Opus depend on the phone's encoders (the format list hides them when missing, but a phone can still fail at save time: the error is shown); Opus needs Android 10+; the loudness job takes about twice as long; ducking has fixed speed / threshold.
- Risks for the first build (Kotlin is the unverified part): `MediaMuxer.OutputFormat.MUXER_OUTPUT_OGG`, `MediaFormat.KEY_FLAC_COMPRESSION_LEVEL`, `EncoderWriter` abstract class with a lambda passed to the super constructor (`MuxWriter`, `FlacWriter`), local functions `emitProcessed` / `emit` capturing many vars, `Math.round(...)`, `hypot` / `sqrt` imports, `'f'.code.toByte()`. Dart: records in `FormatOptions` use, `switch` expressions on enums.
### Next steps (session 36 view)
1. Import `Fyleon-session36.zip` (contains 34 + 35 + 36), run Android Build; if it fails send the FIRST error lines.
2. Phone test (the sessions 34 / 35 lists plus): save as Opus and FLAC (play them), noise reduction on a noisy recording (Hear 15 seconds first), loudness -16 on a quiet voice (result screen shows the LUFS line), background music with ducking, Stop after 3 songs, Music widget line while playing.
3. Audio plan status: finished except MP3 and real crossfade (see MUSIC_PLAN.md). Then other roadmap areas (EPUB reader, code editor, Office, AI Vault).

## Session 35: BIG batch 4 (code written, NOT compiled)
Owner asked "what is left in music?" and said "Start": the list is in MUSIC_PLAN.md ("What is still open"). Done now:
1. **Background music mix** (`AudioEditor.kt`): `exportSegments(..., fx, bed, ...)`; `BedReader` + `decodeBedToFile` (bed decoded once to `<output>.bed` in the result's format, max 10 minutes, loops, deleted on success / cancel / error); mixed after the voice clean-up and before fades / gain (`raw = main + bed * bedGain`). Dart: `BedMusic` (`edit_logic.dart`), editor card "Background music" (FilePicker, volume slider), `bed:` argument of `audioExportSegments`, `MainActivity.kt` passes `call.argument<Map<String, Any?>>("bed")`; the "Hear 15 seconds" sample includes the music.
2. **Limiter + Fyleon spatial sound** (`tool/templates/AudioFx.kt`, copied by `patch_audio_editor()`): `Virtualizer` (strength 0-1000 from 0-100 %) and `DynamicsProcessing` limiter on the player's audio session; native `audioFxApply`; `AudioEngine.applyFx` / `fxStatus` / session-id listener; `EqSettings.spatial`, `limiter`, `useLimiter` (limiter is always on while the boost is used); equalizer panel: limiter switch, spatial slider, honest "this phone does not support it" text.
3. **Soft transition between songs**: `fadeBetweenVolume` (pure), `AudioEngine.setFadeSeconds`, `fadeBetweenProvider`, sheet in the player More menu ("Fade between songs...", 0-10 s). Skips while the sleep timer's own fade runs.
4. **Position saved while the screen is closed**: `AudioEngine.enableAutoSave(prefs)` every 5 s (key `music_saved_queue_v1`).
5. **Recorder**: `CustomRecordProfile` (format / sample rate / mono-stereo / bit rate, validation + advice, saved as `recorder_custom_v1`), "Custom" chip with its editor, microphone picker (`listInputDevices`, `RecordConfig(device:)`, saved as `recorder_device_v1`, refresh button); the profile summary now shows 22.05 kHz correctly.
6. **Merge screen**: voice clean-up card, `fx` passed to the export.
- Tests: `test/session35_test.dart` (bed rules, fade maths incl. very short songs, EQ spatial / limiter fields + old saves, custom recording profile, native / wiring file checks). Static audit scripts re-run: no missing imports or members (same 9 known false alarms).
- Honest limits: mixing has no "ducking" (music does not lower itself while the voice speaks; the owner sets one fixed volume); the bed uses at most its first 10 minutes then repeats; the spatial effect / limiter depend on the phone (reported honestly); soft transition is a fade, not a crossfade; custom quality is only as good as the phone's encoder allows.
- Risks for the first build: Kotlin `AudioFx.kt` (`Virtualizer`, `DynamicsProcessing.Config.Builder` 9 arguments, `Limiter` constructor), `AudioEditor.kt` (`BedReader`, nested decode inside the sink lambda, captured vars), Dart: `RecordConfig(device:)` / `listInputDevices` names in `record` 6.2.1, `androidAudioSessionIdStream`, record-typed `ValueNotifier`.
### Next steps (session 35 view)
1. Import `Fyleon-session35.zip`, run Android Build, send the first error lines if it fails.
2. Phone test: Edit audio > Background music (pick a song, volume, Hear 15 seconds, Save); equalizer panel > limiter + spatial (with headphones) and the boost; More > Fade between songs; kill the app while music plays and open Music (Continue should show the right second); recorder > Custom quality and Microphone list; Merge > clean-up.
3. Still open: see MUSIC_PLAN.md ("What is still open").

## Session 34b: BUG - audio editor stuck on the loading spinner (owner's screen recording) - FIXED
- **Good news**: the owner's new zip is identical to session 33 and the app runs: **the build with the sessions 31-33 code is GREEN and works on the phone** (editor, equalizer, queue, menus were visible in the recording).
- **Bug**: opening "Edit audio" on a 32:32 m4a (22.7 MB) showed only a spinner for 40+ seconds. Cause: `_load()` awaited the waveform = the native engine decoded the WHOLE 32-minute file before the editor showed anything, and the waveform shared the single export thread, so repeated opens queued several full decodes and a Save would have waited behind them.
- **Fix**: (1) the editor now opens as soon as the length is known (tags read with timeouts); (2) the waveform is read afterwards in the background with a progress bar ("Reading the waveform... 42 %") while start / end / fades can already be set; "Normalise" waits for it; (3) native `peaks()` runs on its own thread `peakPool` with progress events (`peaksProgress`), its own cancel counter (`peaksGen`, `cancelPeaks()`; a new waveform request or leaving the screen stops the old job) and no longer resets the export's cancel flag; (4) decoder hint `KEY_PRIORITY = 1` (not real-time) to decode faster; (5) the merge screen reads tags with timeouts as well.
- `test/session34_test.dart` checks these properties (file-level). Not run.
- Honest: decoding 30+ minutes still takes some seconds (shown as progress); the waveform of a very long file is exact but not instant. If it is still too slow on the owner's phone the next step is sparse sampling (seek + short windows) with an "approximate" flag.
### Next steps
1. Import the new ZIP, run Android Build, check: Edit audio on the 32-minute recording opens at once, waveform fills in with a progress bar, Save works while the waveform is still reading.
2. Tell me what else is wrong in the other screens (recording / screenshots as before).

## Session 34: static audit instead of new features (no code feature added)
Owner said "Start" again with no build log. Three sessions (31, 32, 33) of unverified code are stacked, so a **static audit** was done (scripts in the chat, results here):
- every relative import resolves; **no project symbol is used without being imported** (a script scanned all of lib/ for class / enum / function / provider names defined in other files); every `AudioEngine.instance.X`, `NativeBridge.instance.X`, `MusicMetaCache.instance.X` member and every `xProvider.notifier.Y` member used by the new code exists; every call of the new screens / dialogs uses existing parameters; braces / parentheses balance in all new files.
- **One real problem found and fixed**: `test/session25_test.dart` calls `clock(...)` (our function in `music_logic.dart`) while `flutter_test` may also export a `clock` from package:clock = "ambiguous name" error that would stop that test file from loading. Fixed with `import 'package:flutter_test/flutter_test.dart' hide clock;`. (If another test ever calls `clock(` do the same.)
- False alarms of the script (old code, compiled before): `formatDate`, `formatClock`, `openFile`, `passwordProvider`, inherited `toggle / remove / rename` of `PathSetNotifier`.
- NOT checkable here: signatures of package APIs (just_audio 0.10, record 6.2, google_mobile_ads, file_picker 13) and Kotlin. The next build log is the only real check.
### Rule for the next session
If the owner again sends no build log: do NOT add more features; ask for the log of **Android Build (debug)**, first error lines only. After a green build: phone test lists in the session 31 / 32 / 33 blocks, then new features.

## Session 33: BIG batch 3 - voice clean-up (M6), spatial detection (M7), post-export ad (M8) (code written, NOT compiled)
Owner said "Start" again (no build result of sessions 31 / 32 yet; the ZIP of this session contains 31 + 32 + 33). The reply of session 32 was cut off before its summary: its contents are the "Session 32" block below.
1. **Voice clean-up** (`tool/templates/AudioEditor.kt`): `Biquad` (RBJ high-pass / notch / peaking), `VoiceFx` (high-pass, mains-hum notch 50 / 60 Hz + 2nd harmonic, noise gate with 100 ms hold, speech presence +3 dB at 3 kHz, compressor with make-up, soft limiter). `exportSegments` has a new `fx: Map<String, Any?>?` argument (null = nothing); fx runs first, then fades and gain. Filter formulas were checked numerically in Python (high-pass -3 dB at its cutoff, notch kills 50 Hz and leaves 60 Hz). `MainActivity.kt` passes `call.argument<Map<String, Any?>>("fx")`. Dart: `VoiceFxPreset` list (Off / Clean voice / Lecture or meeting / Strong clean-up), `EnhanceSettings` (preset + hum 0 / 50 / 60) in `edit_logic.dart`; editor card with preset chips, hum chips, **"Hear 15 seconds with clean-up"** (exports a 15 s sample to the cache with the same engine and plays it through `previewClip`), clean-up is applied to every file the editor saves; the result screen mentions it.
2. **Spatial sound detection**: native `spatialInfo` (`AudioManager.spatializer`, API 32+), `SpatialInfo` + `spatialSummary` (pure) in `capability.dart`, `featureStateFor(spatial, tier, spatialAvailable:)`; Device compatibility page shows the honest result. No Dolby claims, no own spatial engine.
3. **Post-export interstitial** (`lib/features/editor/export_ads.dart`): `ExportAds` counts saved results and, when the owner taps Close on the editor / merge result screen, shows the interstitial on every Nth one (`exportInterstitialDue`) through `AdService.tryShowInterstitial` (cooldown). New remote keys. Never while saving.
- Tests: `test/session33_test.dart` (preset sanity + ordering, `EnhanceSettings`, ad policy, remote keys, spatial summary / feature state, native file checks). Not run.
- Honest limits: classic DSP, not AI (no spectral noise reduction yet): it cannot remove loud noise or other voices, and a strong gate / compressor can sound "closed" or "pumping": hence the listen-first button; the 15 s sample ignores fades / volume and uses the selection start; clean-up is not in the Merge screen yet; spatial sound is only reported (the owner switches it in Android Settings).
- Risks for the first build: Kotlin `VoiceFx` (private class with `private val p` used in methods, `Array(ch) { arrayOf(...) }`, `tanh` / `log10` imports), `am.spatializer` / `Spatializer.SPATIALIZER_IMMERSIVE_LEVEL_NONE` (API 32 guard written), Dart `math` alias in the editor, record types in `spatialSummary`.
### Next steps (session 33 view)
1. Import `Fyleon-session33.zip` (contains 31 + 32 + 33), run Android Build, send the first error log if any (three sessions of unverified code are stacked now: if the log is long, send only the FIRST errors).
2. Phone test: Voice clean-up on a noisy recording (Hear 15 seconds, then save), 50 Hz hum, Device compatibility > Spatial sound line, ad after the 2nd saved result; then the session 31 / 32 lists.
3. Ideas left: mix / overlay, MP3 output (licence), video equalizer, spectral noise reduction, own spatial virtualizer, widget "now playing", centre-tile ad.

## Session 32: BIG batch 2 (code written, NOT compiled)
Owner said "Next start now" (no build result of session 31 yet). Session 31 code was re-read once more before building on it.
1. **Browse tab** (Folders / Albums / Artists): `browse_logic.dart` (pure grouping), `browse_ui.dart` (`SongGroupList`, `SongGroupScreen`), `TagIndexNotifier` in `music_prefs.dart` (reads tags of all songs 8 at a time, `hasTags`), `Song.trackNo` + `parseTrackNumber`. The library has 5 tabs: All / Browse / Recent / Favorites / Playlists.
2. **Player**: Queue sheet, Speed and pitch sheet (`setSpeed` / `setPitch`), Skip silence (`setSkipSilenceEnabled`), chips row is now a `Wrap` (A, B, Lyrics, Queue). **Sleep timer moved to `AudioEngine`** (`sleepIn`, `sleepAfterThisSong`, `cancelSleep`, `sleepNote` ValueNotifier; fade of the last 15 s via `sleepFadeVolume`); it keeps running after the player screen is closed. Pure helpers `sleepFadeVolume`, `sleepNoteFor`, `speedLabel` in `music_logic.dart`.
3. **Per-output equalizer**: native `audioRoute` ("speaker" / "wired" / "bluetooth", `AudioManager.getDevices`), `RouteProfiles` + `AudioRoute` in `eq_logic.dart`, `EqNotifier` now tracks the output and the "separate settings" switch (prefs `eq_route_profiles_v1`), the player polls the output every 4 s.
4. **M3U**: `m3u_logic.dart` (`buildM3u`, `parseM3u`, `safeFileName`), playlist menu "Share as M3U file", Playlists tab "Import an M3U playlist file" (`FilePicker.pickFile`, only songs that exist are added, `uniquePlaylistName`).
5. **Recordings list**: popup per recording: Edit audio (opens the editor), Rename (`validateNewFileName`, `finalFileName`; `MusicStats.moved` keeps history + real time), Share, Delete.
- Tests: `test/session32_test.dart` (track numbers, albums / artists grouping, sleep fade + labels, route profiles, M3U build / parse / names, rename rules, `moved`, file checks). Not run; expectations were checked by hand.
- Honest limits: Albums / Artists need the tags of all songs, so the first visit shows a progress line and a big library takes a while; a file picked with the file picker is copied to the app cache on Android, so RELATIVE paths in an imported M3U cannot be resolved (absolute ones work); "after this song" sleep stops at the next song change only (repeat-one never changes); the output check polls every 4 s (a plug-in is noticed within a few seconds); pitch / skip silence are Android features.
- Risks for the first build: Kotlin `audioRoute` (`AudioDeviceInfo` constants, `TYPE_BLE_*` need API 31 guard - written with a guard), Dart: `switch` with local declarations in `_foldersTab`, `Wrap` conversion in the player, `Uri.toFilePath`, `setSkipSilenceEnabled` / `setPitch` names in just_audio 0.10.
### Next steps (session 32 view)
1. Import `Fyleon-session32.zip` (it contains session 31 too), run Android Build, send the first error log if any.
2. Phone test: Browse > Albums / Artists, queue sheet, speed + pitch, skip silence, sleep timer with fade and closing the player, equalizer with "separate settings" + plugging headphones, share a playlist as M3U and import it again, rename a recording (and check "Today" time stays), plus the session 31 list.
3. Ideas left: mix / overlay, MP3 output (licence), video equalizer, M6 voice enhancement (DSP), M7 spatial, M8 ads final, widgets showing now playing.

## Session 31: BIG batch - editor v2, playlists, lyrics, my EQ presets, recorder space guard (code written, NOT compiled)
Owner tested session 30 ("test OK") and asked for bigger updates. New zip checked: repo clean, code identical to session 30 (only `android.yml` has no trailing newline). `import-zip.yml` in the repo is still the old version (no guard).
1. **Audio editor v2** (`tool/templates/AudioEditor.kt`): new `exportSegments(segments, output, format, bitrate, gapMs, fades, gain)`: joins pieces of one or many files, converts different sample rate / mono-stereo to the first piece's format (`Converter`, linear resampling with state across chunks), writes **M4A (AAC)** or **WAV** (`WavWriter`, 44-byte header patched at the end) through a `PcmSink` interface; `export()` is now a wrapper. `MainActivity.kt`: `audioExportSegments`. `NativeBridge.audioExportSegments`.
   - Editor screen: modes **Keep it / Cut it out / Split** (split at the Start handle = two files), format M4A / WAV (+ quality chips for M4A), size estimate for the chosen format, several result files with Play / Share each. Entry for **video**: Music > Tools > "Extract audio from a video..." (uses `FilePicker.pickFile()`), the editor title then says "Extract / edit audio".
   - **Merge** (`lib/features/editor/merge_screen.dart`): select 2+ songs in the library > merge icon; drag order, silence between songs (0 / 0.5 / 1 / 2 s), fades + volume over the whole result, M4A or WAV, result screen with ad. Pure logic in `edit_logic.dart` (`AudioSegment`, `cutOutSegments`, `splitSegments`, `MergePlan`, names, sizes) and `lib/core/utils/list_utils.dart` (`reordered`).
2. **Playlists** (`playlist_logic.dart` pure, `playlist_ui.dart`): "Playlists" tab (library now has 5 tabs), new / rename / delete, "Add to playlist" from the selection bar and the player menu, drag to reorder, swipe to remove, play / shuffle (`MusicPlayerScreen(shuffle:)`), saved in SharedPreferences (`music_playlists_v1`).
3. **Lyrics** (`lyrics_logic.dart` pure LRC parser, `lyrics_sheet.dart`): "Lyrics" chip in the player; reads `<song>.lrc` next to the song; synced lines (several time tags, `[offset:]`, metadata tags hidden), highlight follows the music, tap = seek; plain text works; a helpful message when no file exists.
4. **My EQ presets** (`eq_logic.dart` `UserEqStore`, `eq_sheet.dart`): save the current band settings under a name (max 20, names of built-in presets refused, same name replaces), chips under the built-in ones, long-press deletes, a preset made for a different band count is refused with a message.
5. **Recorder free-space guard** (`recorder_logic.dart` `storageLevel`, `minutesLeft`; `recorder_screen.dart`): free space + "room for about N min" under the quality line (uses the existing `storageInfo`), refuses to start under 50 MB, warns under 300 MB, checks every 5 s while recording and auto-stops + saves under 50 MB.
- Tests: `test/session31_test.dart` (reorder, cut-out / split, names, merge plan, playlists, LRC parser, user presets, storage maths, native file checks). Not run (no Dart SDK in the chat); expectations were hand-checked.
- Honest limits: merge converts with simple linear resampling (fine for music, not studio grade); fades are linear; MP3 / FLAC / Opus output and mixing two tracks on top of each other are still missing; WAV files are large and limited to ~4 GB by the format (a 6 h limit applies to merges anyway); lyrics only from local `.lrc` files (no embedded tags, no internet); a playlist keeps paths, so moving a song to another folder makes it "not found".
- Risks for the first build: Kotlin in `exportSegments` (lambda captures of `writer` / `conv`, local fun `emit`, `Converter` / `WavWriter` / `PcmSink` private types), `call.argument<List<Map<String, Any?>>>`; Dart: record types in `_buildJobs` / `_saved`, `ReorderableListView` in `merge_screen.dart` and `playlist_ui.dart`, `SegmentedButton` usage, `Utf8Decoder`.
### Next steps (session 31 view)
1. Import `Fyleon-session31.zip`, run Android Build, send the first error log if any.
2. Phone test: merge 2-3 songs (also one mp3 + one m4a), cut out a middle part, split, WAV output, extract audio from a video, create a playlist and play / shuffle it, put a `.lrc` file next to a song and open Lyrics, save and use "my preset", start a recording and read the free-space line.
3. Remaining ideas: mix / overlay, MP3 output (licence check), video equalizer, per-route EQ profiles, M6 voice enhancement (DSP), M7 spatial, M8 ads final.

## Session 30: M5b first part - recorder keeps recording in the background (code written, NOT compiled)
- **Owner's new zip + screenshot**: repo is clean, Dart code identical to session 29, no root zips left. The screenshot shows the **Device compatibility page running on the phone (Android 16, 7.2 GB, 8 cores, High)**: so the session 25-29 code (music, recorder, equalizer, editor, widgets) **compiled and runs**. Still waiting for the owner's phone-test results of those features. `import-zip.yml` in the repo is still the old one without the guard (paste the new one by hand or set PUSH_TOKEN); `remove-foreign.yml` exists.
- **Recording service**: `tool/templates/RecordingService.kt` (foreground service, `foregroundServiceType="microphone"`; it records nothing itself: the Dart `record` plugin records, the service keeps the app alive + shows the notification: title Recording / Recording paused, chronometer, buttons Pause / Resume and Stop, tap opens the recorder via the `OPEN_RECORDER` action; `onTaskRemoved` shuts it down). `MainActivity.kt`: `recServiceStart`, `recServiceState`, `recServiceStop`, native -> Dart `recControl` (notification buttons). `patch_recording_service()` in `tool/patch_android.py` (service + `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MICROPHONE`, `POST_NOTIFICATIONS`, `RECORD_AUDIO`, white mic icon `ic_stat_recording.xml`); run twice on android/ = idempotent, manifest well-formed.
- **Recorder screen**: asks the notification permission (Android 13+), starts the service BEFORE the recording, checks 400 ms later that the service really came up (only then the recording may go on in the background; otherwise the old rule stays: it pauses when the app is left), pause / resume update the notification, notification buttons call pause / resume / stop in Dart, the service is stopped on stop / discard / leaving the screen.
- **Recovery**: a hidden working file (`.recording_<ms>.m4a|wav`) that is still there when idle = interrupted recording; a card offers Recover (renamed `Recovered recording <time>.m4a`, real start time kept) or Delete. Honest: a file cut off like this may not play (an unfinished m4a / wav can lack its header).
- Tests: `test/session30_test.dart` (recovery names, native files, manifest). Not run.
- Honest limits: swiping the app away from recents stops the recording (file kept as an interrupted recording); the recording is only as safe as Android lets a foreground service be on that phone (battery savers of some makers can still kill it); Play Console needs the microphone foreground-service declaration (RELEASE_CHECKLIST.md).
- Risks for the first build: Kotlin `Notification.Action.Builder(Icon, title, PendingIntent)`, `setForegroundServiceBehavior`, `startForeground(id, n, type)`; Dart nothing new from packages.
### Next steps (session 30 view)
1. Import `Fyleon-session30.zip`, run Android Build, send the log if it fails.
2. Phone test (all earlier lists + this): start recording, press Home, lock the screen, wait, open the notification, Pause / Resume / Stop from it, check the file; swipe the app away during a recording and look for the "Interrupted recording" card next time.
3. Then: merge / mix in the audio editor, video equalizer, user EQ presets.

## Session 29b: owner's new repo zip checked + two small features (code written, NOT compiled)
- New upload: the repo is **clean again** (pubspec.yaml = Fyleon, no foreign folders). `pubspec.lock` was updated by CI and resolved `record 6.2.1` (so `flutter pub get` works); it was copied into this ZIP.
- **DANGER still open**: two zip files sit in the repo ROOT: `Fyleon-session28.zip` (old) and `RemoteLinkDesk-round31 (1).zip` (another project). `import-zip.yml` imports EVERY zip in the root on the next push of a zip, so the RemoteLinkDesk zip would pollute the repo again. The owner must delete both files from the repo root (GitHub > file > Delete) BEFORE uploading the next zip. The repo's `import-zip.yml` is still the old version without the guard; the new one in this ZIP is only applied if the secret PUSH_TOKEN exists, otherwise paste it by hand.
- **Device compatibility page** (Settings): phone facts (Android name, RAM, cores, low-memory mode), tier Basic / Standard / High, state of each audio feature. Pure helpers in `capability.dart` (`androidVersionName`, `tierLabel`, `featureLabel`, `stateLabel`, `ramLabel`). Closes the M0 leftover.
- **Lock-screen cover**: the song the player is opened on gets its own cover picture in the notification / lock screen (`coverUriFor` writes it to the cache; `QueueSong.artUri`; `coverFileName` = md5 of the path). Covers of the other songs in the queue are not prepared in advance (slow).
- Tests: `test/session29_test.dart`.
- Build status: still no log of a real compile of the music / recorder / editor code. Send the next Android Build log.
### Next steps
1. Delete the two root zips, import `Fyleon-session29.zip`, run Android Build (debug), send the first real error log.
2. Then (only after a green build): rest of M4 (merge / mix / formats) or M5b recorder service or video equalizer.

## Session 29: REPO POLLUTION FOUND (build #70) - read this first
Owner uploaded the repo zip from GitHub after build #70 failed ("0 tests passed, 43 failed", `ConsumerState` / `flutter_riverpod` not found). Cause (NOT the music code): files of **other projects (Tuviboo, RemoteLinkDesk)** had been imported into the Fyleon repo by `import-zip.yml` (it copies every file of an uploaded zip over the repo). They **overwrote** Fyleon's `pubspec.yaml` (it said `name: tuviboo`, no flutter_riverpod), `pubspec.lock`, `analysis_options.yaml`, `.gitignore`, `README.md`, `HANDOVER.md`, and added folders (`app/ docs/ host/ ios/ shared/ tools/ scripts/ setup_once/ tv/ wear/ web/ lib/app lib/application lib/domain lib/core/crypto lib/core/platform assets/icons test/app test/application test/core test/security test/support`, `Cargo.*`, `BLUEPRINT.md` ...). So build #70 says nothing about the Fyleon code; the music / recorder / editor code has STILL never been compiled.
### Fix delivered in this ZIP
- Fyleon's own `pubspec.yaml`, `pubspec.lock`, `analysis_options.yaml`, `.gitignore`, `README.md`, `HANDOVER.md` are back (import this zip, it overwrites them).
- `tool/foreign_paths.txt` = exact list of foreign paths; workflow `.github/workflows/remove-foreign.yml` (Actions > Remove foreign files; dry_run = true first, then false) deletes them and commits. It refuses to run until pubspec.yaml is Fyleon's. Workflow files from a zip are only applied if the secret PUSH_TOKEN exists; otherwise the owner creates `remove-foreign.yml` by hand (GitHub > Add file > Create new file, paste the content).
- `import-zip.yml` now rejects (and deletes) a zip whose pubspec name is not `fyleon` or that contains `Cargo.toml`.
- `test/repo_clean_test.dart` fails if pubspec is not Fyleon's or any foreign path exists again.
### Order for the owner
1. Upload this zip (import-zip). 2. Add / run `Remove foreign files` with dry_run = true, read the list, run again with dry_run = false. 3. Run Android Build (debug). 4. Send the first real error log: the first Dart compile errors of sessions 25-28 will appear then.
### Never again
Only zips named like Fyleon and made in a Fyleon chat go into this repo. Other projects need their own repository.

## Session 28: M4 first part - audio editor (trim, fade, volume, save as M4A) - code written, NOT compiled
Owner said "Start" again, so the next music phase (M4) was started. Builds of sessions 25-27 were not reported yet: fix their compile errors first if a log shows any.
- **Engine** `tool/templates/AudioEditor.kt` (copied next to MainActivity by new `patch_audio_editor()`; also committed in android/): `peaks` (waveform + overall peak), `export` (decode any format the phone can decode with MediaExtractor + MediaCodec, cut to [start, end), fade in / out, gain, AAC-LC encoder, MediaMuxer .m4a, written as `<name>.part` and renamed, cancel flag, progress). One job at a time on its own thread. `MainActivity.kt`: `audioPeaks`, `audioExport`, `audioExportCancel`, native -> Dart `editProgress`.
- **Dart**: `lib/features/editor/edit_logic.dart` (pure: `EditPlan` + validation, `fadeGain` (same formula as Kotlin), `peakToGainDb`, `editedFileName`, size estimate), `audio_editor_screen.dart` (waveform, range slider, preview, fades, volume + Normalise, quality chips, Save with progress / Cancel, result screen), `NativeBridge.audioPeaks / audioExport / cancelAudioExport / onEditProgress`, `AudioEngine.previewClip` (preview uses the shared player because just_audio_background allows one player only), entry "Edit audio (trim, fade, volume)" in the music player's More menu. Capability: new `AudioFeature.editor` (one-time "OK, Continue" on slow phones).
- **Ads**: none while saving; result screen shows one large native ad (`NativeMediaAd`) + the banner. No interstitial yet (M8).
- **Safety**: the original is never changed; output is `<name> (edited).m4a` (or `(edited 2)` ...) next to it (fallback: app folder `Edited`); a cancelled / failed save leaves no half file; the saved file gets a Fyleon time (`fyleonImport`) and is scanned into the media database.
- Tests: `test/session28_test.dart` (plan validation, fade maths, normalise, names, sizes, capability, native file checks). Not run.
- Honest limits: output is always AAC in .m4a (a very small quality loss from re-encoding is normal); no middle-cut / split / merge / mix / other formats yet; fades are linear; a very long file takes time and needs the app open (no background export service yet); the waveform decodes the whole file once (a few seconds for a long song). HE-AAC sources whose decoder changes sample rate midway are rejected with a message.
- Risks for the first build: Kotlin in `AudioEditor.kt` (MediaCodec buffer handling, `MediaCodecInfo.CodecProfileLevel.AACObjectLC`, lambda captures of `var writer`), Dart `ClippingAudioSource(child: AudioSource.uri(...), tag:)`, `Slider` / `RangeSlider` value types.
### Review pass (session 29, no new feature)
Owner said "Start" again without a build result, so instead of stacking more unverified code the new Dart / Kotlin of sessions 25-28 was re-read against the real repo symbols (providers, FileItem, EmptyState, BottomSafe, ad settings, Kotlin helpers). All external names used were found. One real bug fixed: songs with the SAME time could be ordered differently in the list and in the queue (tapping one could play its neighbour). `sortSongs` now breaks ties by path and the library builds the queue from the rows exactly as shown (test added in session27_test.dart). The packages' own APIs (just_audio 0.10.x, record, google_mobile_ads, Kotlin MediaCodec) could NOT be checked: no Dart SDK and no package sources in the chat.
### Next steps (session 28 view)
1. Android Build with this ZIP; send the failing part of the log if any (several sessions of unverified code are stacked now).
2. Phone test: open a song > More > Edit audio: waveform appears, handles move, preview plays only the selection, Save makes `(edited).m4a`, it plays, original unchanged, Cancel works.
3. Then: rest of M4 (merge / mix / formats), M5b recorder service, or video equalizer + lock-screen cover.

## Session 27: M2 first part - real dates, "Continue", A-B repeat - code written, NOT compiled
Owner said "Start" again, so the next music phase (M2 engine foundations) was started. Nothing from builds #67+ was reported yet; fix any compile error from session 25 / 26 first if the next log shows one.
- **Real "added" date**: native `audioDates` (MediaStore DATE_ADDED, path -> ms) in `MainActivity.kt`, `NativeBridge.audioDates()`, `mediaDatesProvider`. `addedTimeOf(..., storeMs:)` order: Fyleon time (recording / import) > media database > file-system time; new `TimeSource.mediaStore` with its own label; bad times (before 2000 / future) are ignored. `Song.storeAddedMs`; library, grouping, sorting and the details sheet use it. If Android refuses the query (no media access) the map is empty and the old file-time rule applies.
- **Continue after restart**: `SavedQueue` (pure) + `savedQueueProvider`; the player saves queue / song / position every 5 s and on close; the library shows a "Continue" bar (with Forget) when nothing is loaded; tapping it reopens the queue at the saved second (`MusicPlayerScreen(startAt:)`). Songs that no longer exist are dropped; a long queue is trimmed to 600 around the current song.
- **A-B repeat**: `AbLoop` (pure) + A / B chips and a Clear button in the player; resets when the song changes.
- Tests: `test/session27_test.dart` (date order and bad values, grouping by media-database time, saved queue round trip / missing songs / trimming, A-B rules, native file check). Not run.
- Honest limits: the position is saved only while the player screen is open (not while music plays with the screen closed); crossfade does not exist in just_audio (needs a second player or native engine); lock-screen cover picture still missing; gapless depends on the files (ExoPlayer does it for most MP3 / AAC with proper tags).
- Risks: Kotlin `contentResolver.query(...)?.use { }` block; `Text.rich` / `ActionChip` usage in the player.
### Next steps (session 27 view)
1. Android Build with this ZIP; send the failing part of the log if any.
2. Phone test: Continue bar after force-closing, A-B loop, dates ("Added" in the details sheet should say "Android media database"), plus the earlier lists.
3. Next phase to choose: M4 audio editor, M5b recorder service, or the rest of M2 / M3 (video equalizer, lock-screen cover, user presets).

## Session 26: capability contract (M0) + equalizer (M3 first part) - code written, NOT compiled
Owner said "Start" after build #66 was fixed, so the next music phases were started (M0 + M3, as proposed).
- **Capability contract**: `lib/core/capability/capability.dart` (pure): `DeviceFacts` (RAM, low-RAM flag, Android version, cores) -> `DeviceTier` low / mid / high (unknown stays mid), `AudioFeature`, `FeatureState`, `lowPerformanceMessage()`. Native `deviceInfo` in `MainActivity.kt`, `NativeBridge.deviceFacts()`.
- **Equalizer**: `AudioEngine` player now has `AudioPipeline(androidAudioEffects: [AndroidLoudnessEnhancer, AndroidEqualizer])`; `applyEq()`, `eqBands()`. `lib/features/music/eq_logic.dart` (pure: 8 presets as 5 reference points stretched over the phone's real bands, `EqSettings` saved as JSON), `eq_sheet.dart` (panel: switch, preset chips, band sliders = Custom, volume boost 0-6 dB, Reset; a one-time "OK, Continue" dialog on slower phones). Button in the music player toolbar; settings applied when the player opens. OFF by default.
- Tests: `test/session26_test.dart` (tiers, facts, messages, preset maths incl. interpolation and limits, settings round trip, custom-vs-band-count fallback, labels, native file checks). Not run (no Dart SDK in the chat).
- Honest: the equalizer is the phone's own effect (band count and limits differ per phone; a few phones give no equalizer at all, the panel then says so). No limiter, so boost is capped at 6 dB. Not in the video player yet (video uses `FxChain` in Media3Engine.kt; sharing the same settings = next step). The effect panel needs a song loaded first.
- Risks for the first build: `AudioPipeline` / `AndroidEqualizer` / `AndroidLoudnessEnhancer` API names in just_audio 0.10.x (`parameters`, `bands`, `setGain`, `setTargetGain`, `setEnabled`), `ActivityManager.isLowRamDevice` Kotlin property.
### Next steps (session 26 view)
1. Android Build with this ZIP; send the failing part if any. Then phone test: equalizer on / off, presets, sliders, boost; the Music / Recorder / widget list from session 25.
2. Next phase to choose: M2 engine foundations (queue persistence, MediaStore dates, gapless, A-B) or M4 audio editor or M5b recorder service.

## Session 25: Music v1 + Voice Recorder v1 + home-screen widgets (Videos, Gallery, Music, Voice Recorder) - code written, NOT compiled
Owner asked (Gujlish): read the zip + `Fyleon-Music-Audio-System-Blueprint.md`, start the music features phase by phase, and add 4 home-screen widgets (Video, Gallery, Music, Voice recording), each with the Fyleon logo, tap = that feature opens directly; the existing GPS Camera widget must stay as it is.
The blueprint is now in the repo as `MUSIC_AUDIO_BLUEPRINT.md`; the phase split + decisions are in **`MUSIC_PLAN.md`** (read it before the next music session).
### Build #66 result (owner's screenshot) and fix
- Android Build #66 failed: `lib/features/gallery/photo_index.dart:144` used `scan.byCategory` on a nullable `ScanResult?` (code from the Gallery sessions, never compiled before). Fixed with `scan?.byCategory`. That same error also stops `test/session23_test.dart` from loading = the "1 failed" of "251 tests passed, 1 failed" (very likely; if a test still fails after this fix, send the name of the failing test from the "flutter test" step log).
- No error was reported in the new Music / Recorder / widget code (the compiler printed only the photo_index error). `record_android` prints a harmless warning about the Kotlin Gradle Plugin (future Flutter versions); watch for a newer `record` release.
- Settings > Permissions now lists **Microphone** (`RECORD_AUDIO`, switch like the others).
### What is new
- **Widgets (4)**: `tool/templates/widgets/` (`FyleonShortcutWidgets.kt` = base class + `VideoWidget`, `GalleryWidget`, `MusicWidget`, `RecorderWidget`; 2 layouts small / wide; gradient backgrounds; picker preview cards; strings) copied by new `patch_widgets()` in `tool/patch_android.py` (receivers in the manifest, `RECORD_AUDIO`, microphone `required=false`). Pictures made by `tool/make_widget_assets.py` (Fyleon logo inside each symbol; also `assets/icon/widget_*.png`). One tap = `MainActivity` action -> `fyleonRouteForAction()` -> `takeRoute` -> `home_screen._checkRoute()` opens VideoLibrary / Gallery / MusicLibrary / Recorder (cold start and running app). **GPS Camera widget files untouched** (its action now goes through the same route function; behaviour identical). `patch_android.py` was run twice on the real android/ folder: idempotent, manifest well-formed, all 5 receivers present.
- **Home widgets screen** (Files > Categories > "Home widgets"): five cards with "Add" = `AppWidgetManager.requestPinAppWidget` (new native `pinWidget(name)`); fallback text for launchers that refuse.
- **Music library** (`lib/features/music/music_library_screen.dart`): Files > Audio now opens it. Tabs All / Folders / Recent / Favorites, search (title, artist, album, file, folder), sort (8 options), groups Today / Yesterday / exact date with the time, "Date unavailable" is never invented, multi-select (favorite, share, Trash), pull to refresh, banner + small native ads between songs, mini player.
- **Music player** (`music_player_screen.dart`, replaces the old audio pane in `media_player_screen.dart`; opening any audio file uses it with the songs of the same folder as the queue): cover art from the file (native `audioArt`) or Fyleon default art; title / artist / album / format / size / duration; seek bar; centred row [10 s back] [Play/Pause] [10 s forward]; speed chip; shuffle / previous / next / repeat; favorite, share, details sheet (tags, bitrate, sample rate, codec, added time with its source, modified, last played, play count), sleep timer (15 / 30 / 60 min, after this song); large native ad slot(s) + banner. Controls are pinned at the bottom, only the middle scrolls.
- **Native**: `audioInfo` (title, artist, album, genre, year, track, duration, bitrate, mime, sample rate, channels, codec, hasArt) and `audioArt` (JPEG scaled) in `MainActivity.kt`; `NativeBridge.audioInfo/audioArt/pinWidget`, class `AudioTags`.
- **Voice Recorder v1** (`lib/features/recorder/`): timer, level meter, Start / Pause / Resume / Stop / Discard, profiles Voice note / Standard / High quality / Studio WAV (only encoders the phone supports are offered), recordings list (play, delete), files in `Recordings/Fyleon` (fallback: app folder), hidden working file renamed on stop, real recording time kept. New package `record`. Leaving the app PAUSES the recording (no service yet). No ads while recording.
- **Ads**: new `lib/features/ads/native_media_ad.dart` (large native, medium template, muted video, collapses when not loaded); remote keys `ads.musicBanner`, `ads.musicNativeSlots` (0-2, default 1), `ads.musicListNative`. No interstitial on the music player / recorder (see MUSIC_PLAN.md).
- `AudioEngine.loadQueue()` + `queuePaths`; music keeps playing after the player screen closes.
- Tests: `test/session25_test.dart` (dates, grouping, stats, sort, search, seek, labels, slot policy, AudioTags, remote keys, recorder logic, widget routes + a file-level check of Kotlin / manifest / resources for all five widgets). The expectations were checked by hand and a Python port of the date logic; Dart was NOT run.
### Risks for the first build (send the failing line if the analyzer complains)
`just_audio` `setAudioSources` / `audioSource` (0.10.x), `record` API (`RecordConfig`, `isEncoderSupported`, `onAmplitudeChanged`, `cancel`) with the version the CI resolves (constraint 5.1.2 - 7.0), `NativeAdOptions` / `VideoOptions` / `MediaAspectRatio` names in google_mobile_ads, sealed-class `switch` in the library list, `FontFeature` import, `Permission.microphone`. Kotlin: `MediaMetadataRetriever` METADATA_KEY_* constants, `requestPinAppWidget`, `RemoteViews.setInt(..., "setBackgroundResource")`.
### Honest limits
- Dates: "added" = file-system time on the phone (NOT MediaStore DATE_ADDED yet; M2). Only recordings have a Fyleon time. Labels say where the time comes from.
- No equalizer, no audio editor, no foreground recording service, no lock-screen artwork, no gapless / crossfade / A-B / queue persistence, no capability / "OK, Continue" gate yet (M0 contract, M2-M8 in MUSIC_PLAN.md).
- Widgets only show a picture; they cannot show live data. Pinning from inside the app needs Android 8+ and a launcher that supports it.
- The centre media tile never shows an ad (cover or default art only); native ad in the centre = M8.
### Next steps (session 25 view)
1. Android Build (debug) with this ZIP (the build #66 error is fixed); paste the failing log part if any.
2. Phone test = "Device test list" in MUSIC_PLAN.md (music, recorder, widgets x5). Screenshots of anything wrong.
3. Then M0 capability contract + M3 equalizer (or M2 engine foundations) - owner decides; see MUSIC_PLAN.md.

## Session 24: Gallery finish - ads, Trash in the viewer, date taken, Places - code written, NOT compiled
Build of session 23 succeeded on GitHub (owner confirmed). Owner asked: native + interstitial ads in the Gallery like the other pages, a Trash option in the picture viewer, and "200% complete" Gallery.
### What is new
- **Native ads in the Gallery** (same `NativeAdTile`, same remote settings: `nativeEnabled`, `nativeEveryNItems`, `nativeMaxPerList`): in the timeline between blocks of pictures (one ad after about `rows x 2` rows, never over a picture, never before the first block; a long day/month is split into blocks), and in the Albums / Places grids. Tiles stay invisible until loaded. Banner stays at the bottom.
- **Interstitial**: after the picture viewer or the collage screen is CLOSED the Gallery calls `adService.onFileClosed()` = the normal rule (every Nth close + minimum gap from remote settings). Never before a picture opens.
- **Viewer: Move to Trash** - trash icon in the top bar AND a round trash button next to the bottom pill. Confirm dialog, restorable 30 days, then the next picture is shown (viewer closes when it was the last). Stops a running slideshow, updates Gallery / file lists / Favorites / Stars.
- **Use date taken (EXIF)** in the View menu: timeline, group headers and Jump to date use the EXIF date instead of the file date (photos copied from elsewhere land at the right day). 
- **Places chip**: pictures grouped by GPS (grid cell ~2 km), card shows the cover, place name (phone's own geocoder, coordinates fall back offline) and count. Tap opens the pictures like an album.
- `photo_index.dart`: reads EXIF date + GPS of JPEGs once (first 256 KB each, in an isolate), cached in `photo_index_v1.json` in the app support folder, re-read only when size or date of a file changed. Built ONLY when "date taken" is on or Places is opened. Nothing leaves the phone except the place-name lookup done by the phone's geocoder.
- Jump to date now finishes on the real header (`ensureVisible`) because native ads have no fixed height.
- Tests added to `test/session23_test.dart`: PhotoMeta json, takenTime, timeline with date taken, place clusters, `readPhotoMetas` with a real JPEG fixture.
### Risks for the first build
`geocoding` Placemark fields (`locality`, `subLocality`, `subAdministrativeArea`, `administrativeArea`, `country`), `Scrollable.ensureVisible`, slivers list with `SliverToBoxAdapter(NativeAdTile)`. Send the failing line if any.
### Honest limits (still NOT in the Gallery)
- No native MediaStore index (timeline still comes from the storage scan; refresh is automatic; first "date taken" read of a big gallery takes a while, then it is cached).
- No wallpaper / contact-picture "Set as" (needs Kotlin + permission), no face / object search, no cloud.
- The Safe folder is PIN-protected but its files are not encrypted yet (needs a crypto package decision).
- Editor: no curves, healing, stickers, frames; crop is ratio + zoom + pan. RAW / TIFF / JXL / PSD and HEIC without phone support: Format Packs.
- Native ad tiles are rebuilt when scrolled far away (same behaviour as the other pages).
### Next steps (session 24 view)
1. Android Build (debug); paste the failing log part if any. Then phone test: ads show between photos (use a debug test-ads build), interstitial after closing 4 pictures, trash icon in the viewer (top + bottom), date taken on/off, Places (needs photos with GPS, e.g. GPS Camera), jump to date.
2. Then Music v1.

## Session 23: Gallery part 3 (rest of the Gallery) + build #64 fix - code written, NOT compiled
### Build #64 fix (from the owner's GitHub screenshots)
- Error: `'formatDate' is imported from both core/utils/format.dart and gpscamera/gps_format.dart` in `gallery/photo_info_sheet.dart` (2 places). Fix: `import '../gpscamera/gps_format.dart' show formatDecimalCoord;`.
- "198 passed, 1 failed" = `test/video_test.dart` could not LOAD, because it reaches `photo_info_sheet.dart` through the viewer imports. Same fix. (Import-graph check done: no other test reaches it; no other file imports both format files.)
- Session 21 code otherwise compiled in #64 (the log showed only those 2 errors).
### What is new
- **Gallery screen**: search (name or folder), Jump to date (exact scroll offsets, fixed 44 px headers), View menu (group by + pictures per row), More menu (Refresh, Find duplicates, Recently deleted = Trash), auto refresh when the app comes back after 45 s and whenever the editor / markup / collage / batch tools save something (`galleryDirty` notifier in `gallery_tools.dart`), no spinner flicker on refresh.
- **Selection menu (...)**: Copy to album, Move to album (pick a folder or create a new album in Pictures/), Rename (pattern with {n} and {name}, keeps Favorites/Stars), Collage (2 to 9), Resize / convert, Move to Safe folder.
- `gallery_tools.dart` (pure, tested): search, timeline metrics + offsets, rename pattern, batch convert (resize, JPG quality, JPG/PNG, ASCII watermark, strips EXIF/GPS), collage layouts + cover-crop + compose, exact duplicate finder (same size + SHA-256, never deletes by itself).
- `gallery_actions.dart`: album picker, copy/move, rename, Safe move, Resize/convert sheet with progress + Stop (copies go to a "Fyleon Output" folder next to the originals).
- `collage_screen.dart`: layouts per picture count, spacing, 6 background colours, saves to Pictures/Fyleon Collages.
- `duplicates_screen.dart`: groups with thumbnails, Auto-select (keeps the OLDEST of each group), "Move N to Trash" with confirm.
- `markup_screen.dart`: Pen, Highlighter, Arrow, Box, Circle, Text, **Redact (solid opaque black box, not blur)**, 8 colours, thickness, Undo/Redo, saves a copy (`_marked`) or replaces. Same painter for preview and full-size export. Pictures above 4096 px are drawn at 4096 px.
- **Editor**: Straighten (-20..+20, auto-crop without empty corners), Highlights, Shadows, Tint (all in the same LUT pass as exposure/warmth).
- **Viewer menu (...)**: Markup, Share without location, Slideshow 3/5/8 s (screen stays on, tap stops, stops at the last picture).
- Tests: `test/session23_test.dart` (tools, collage, duplicates with real temp files, batch convert, straighten, light curves, arrow wings).
### Risks for the first build
`img.drawString(font: img.arial24, ...)`, `img.compositeImage`, `PopupMenuButton.iconColor`, `CheckedPopupMenuItem`, `ui.instantiateImageCodec(targetWidth/targetHeight)`, `showDatePicker`. If the analyzer complains, send the line.
### Honest limits (what the Gallery still does NOT have)
- No live MediaStore index (timeline uses the one-time storage scan; refresh is automatic but a scan takes seconds on big phones). Timeline time = file modified time, not EXIF date.
- No map view / Places, no set-as-wallpaper / contact picture, no object or face search, no cloud.
- The Safe folder is PIN-protected but its files are NOT encrypted yet (needs a crypto package decision; see SECURITY.md).
- Editor: no curves/levels, no healing/clone, no stickers/frames/layers, crop is by ratio + zoom + pan (no free handles). Saving a JPEG drops EXIF (also location).
- Formats: HEIC/AVIF only if the phone decodes them; RAW/TIFF/JXL/PSD not in the Gallery (see Format Packs F4).
- Watermark: letters and numbers only (built-in bitmap font).
### Next steps (session 23 view)
1. Android Build (debug) with this ZIP. Paste the failing log part if any.
2. Phone test (Gallery): search; jump to date on 5000+ photos; copy / move / new album; rename 10 photos; collage with 2, 4, 9 photos; resize 5 photos and check "Fyleon Output"; duplicates (copy a photo first); markup on a screenshot (redact, text, arrow) and open the result elsewhere; editor straighten / highlights / shadows / tint; slideshow; share without location.
3. Then Music v1 (or MediaStore index / Safe-folder encryption if the owner prefers).

## Session 22: Gallery part 2 = photo editor upgrade - code written, NOT compiled
Owner chose "Gallery part 2 (editor undo/redo, compare)". Sessions 18-22 are all uncompiled: run **Android Build (debug)** first.
### What is new
- `lib/features/gallery/edit_history.dart` (pure, tested): `EditHistory<T>` undo / redo (limit 60). Buttons = one step; one slider drag = one step (checkpoint on finger down); a touch without change is skipped.
- `viewer/image_editor_screen.dart`: AppBar **Undo / Redo / Reset all / Save**; **Hold to compare** (button bottom right, or long-press on the picture) shows the original with an "Original" label; "Discard your edits?" prompt on close / back (also after a back gesture).
- Tools now: Crop, Rotate, Filters, **Light** (exposure -1.5..+1.5 stops, brightness, contrast), **Color** (color, **warmth**), **Detail** (**sharpen**, **vignette**). `EditParams` got `exposure`, `warmth`, `sharpen`, `vignette` + `==` (old fields and old tests unchanged).
- `applyLight()` (pure, tested): exposure + warmth in one pass with look-up tables (own code, not the `image` package's `exposure` option, to avoid guessing its meaning). Sharpen = 3x3 convolution (`img.convolution`), vignette = `img.vignette`.
- Tests: `test/session21_test.dart` group "editor part 2" (history, equality/identity, applyLight maths, applyEdits with all new steps).
### Risks for the first build
`img.convolution(filter:, div:, amount:)` and `img.vignette(start:, end:, amount:)` argument names (image 4.x), `Image.convert(format:, numChannels:)`, `PopScope.onPopInvokedWithResult`. If the analyzer complains, send the line.
### Honest limits
- Preview is rendered from a 1280 px copy; Save re-renders the full picture (slow on 50 MP photos). Saving a JPEG drops EXIF (location too) because the picture is re-encoded.
- Not done: straighten (free angle), highlights/shadows, tint, curves, markup (pen/text/arrows), free-hand crop handles, HEIC/GIF editing.
### Next steps (session 22 view)
1. Android Build (debug), paste the failing log part if any.
2. Phone test: open a photo > Edit; every tool; Undo / Redo after slider drags and chips; Hold to compare; close with unsaved edits; Save as copy and Replace; check a big photo; look at the saved picture in another gallery app (rotation, colours).
3. Then Gallery part 3 (MediaStore index, add to album / move, markup, straighten) or Music v1 - owner decides.

## Session 21: Gallery v1 (part 1) - code written, NOT compiled
Owner chose **Gallery v1** (image system) as the next work after reading the repo. Sessions 18-21 are all still uncompiled: run **Android Build (debug)** first.
Built on the existing storage scan (`storageScanProvider`, images category), so no new native code and no new packages.
### What is new (files, all in `lib/features/gallery/`)
- `gallery_logic.dart` (pure, tested): group by day / month / year (Today, Yesterday, "Fri, 20 Nov"), albums = device folders (Camera first, Screenshots second), chips: All, Albums, Favorites, Screenshots, Camera, GIFs.
- `gallery_prefs.dart`: remembers group mode + pictures per row (2-6; +2 on wide screens).
- `gallery_screen.dart`: timeline grid (thumbnails decoded at tile size, low filter quality), group headers with count, pull to refresh, long-press multi-select (select group header / select all), heart + GIF badges, Albums grid -> album screen (same screen with `albumPath`), one banner. Selection bar: Favorite, Share, **Share without location**, Dash, Move to Trash (confirm, 30 days).
- `exif_reader.dart` (pure, tested): camera, lens, date taken, aperture / shutter / ISO / focal length, picture size, orientation, GPS, altitude from the first 256 KB of a JPEG. `stripJpegMetadata` removes EXIF + XMP blocks WITHOUT recompressing; if EXIF orientation is not 1 the copy is re-encoded once (quality 95) with the rotation applied. `makePrivacyCopy` writes it to the temp folder (`fyleon_share_clean`). Non-JPEG files are shared as they are (the app tells the owner).
- `photo_info_sheet.dart`: details sheet (file + EXIF, copy coordinates, hint about location in the picture).
- Changed: `image_viewer.dart` (new optional `items` = swipe through the gallery list instead of the folder; new Info button -> the sheet above), `files_home.dart` (Images tile opens the Gallery; other categories unchanged).
- Tests: `test/session21_test.dart` (grouping, titles, detection, albums, filters, EXIF fixture with GPS, strip). The EXIF fixture and the parser maths were cross-checked with a Python port.
### Honest limits
- Time on the timeline = file modified time (EXIF date is shown in the sheet only). Pictures copied from elsewhere may sit under the copy date.
- HEIC/AVIF show only if the phone can decode them; EXIF is read for JPEG only. RAW, TIFF multipage, SVG special handling: not yet.
- The list comes from the one-time storage scan (needs All files access); there is no live MediaStore index yet, so new photos need pull-to-refresh.
- NOT done from FULL_FEATURE_PLAN 5.4: editor extensions (undo/redo, before/after, exposure/highlights/warmth...), markup tools, add-to-album, batch tools, duplicate finder, map view, private album encryption, animated GIF/WebP play/pause control in the viewer (Flutter plays GIF by default).
### Next steps (session 21 view)
1. Android Build (debug) with this ZIP; paste the failing part of the log (risks: `SliverChildBuilderDelegate` args, record pattern in `_empty`, `PopScope.onPopInvokedWithResult` needs a recent Flutter (ok on 3.47), `img.bakeOrientation`).
2. Phone test: Files > Images opens the Gallery; chips; group by day/month/year; 2-6 per row; open a picture and swipe in timeline order; Details sheet on a camera JPEG (camera + GPS) and on a PNG; long-press select, favorite, share, **share without location** (open the shared copy: no GPS in a gallery app, same rotation), Dash, Trash + restore; Albums tab and an album; scroll speed with 5000+ photos (thumbnail memory).
3. Gallery v1 part 2 (owner decides): editor extensions (undo/redo, before/after compare, exposure, warmth), MediaStore index for instant refresh, add-to-album / move, then Music v1.

## Session 20: GPS Camera, DD Tech Labs Hub credit, legal links, first-start agreement, Permissions page - code written, NOT compiled
Owner asked (Gujlish): (1) add the "Fyleon GPS Camera" feature from `fyleon-gps-camera-feature.md`, tile in the empty 8th slot right of "Apps" in Files > Categories;
(2) splash credit "Powered by DD Tech Labs Hub"; (3) put every page of https://dd-tech-labs-hub.vercel.app/products/Fyleon/ in the app; (4) ask the user ONCE (first start only)
to agree to Terms / Privacy / Disclaimer; (5) Settings > Permissions page with an on/off switch per permission.
**Nothing of this was compiled or run** (no Flutter SDK in chat). The pure maths was checked with Python ports; `test/session20_test.dart` holds the expected values.
Run **Android Build** first and paste the failing part of the log.

### What is new (files)
- `lib/features/gpscamera/`: `gps_format.dart` (coordinates, Plus Code, JPEG header, crop/orientation, compass/level maths), `gps_models.dart` (StampSettings, presets, templates, camera prefs, location facts,
  `buildStampContent`), `gps_policy.dart` (logo hour + shared interstitial rule), `gps_prefs.dart` (saved settings), `gps_ads.dart` (tracker), `gps_constants.dart`, `gps_services.dart`
  (GPS stream, address, optional weather, map tiles), `gps_sensors.dart`, `stamp_renderer.dart` (ONE painter for preview + photo), `stamp_composer.dart` (decode once, crop, stamp, encode once),
  `gps_camera_screen.dart`, `stamp_editor_sheet.dart`, `gps_review_screen.dart`, `gps_settings_screen.dart`, `gps_banner.dart`.
- `lib/features/legal/`: `legal_links.dart` (all 15 website links), `legal_state.dart` (agreement saved on the phone, `legalVersion`), `consent_screen.dart`, `legal_screen.dart` (Settings > Legal & support), `legal_actions.dart`.
- `lib/features/settings/permissions_screen.dart`; Settings gets "GPS Camera", "GPS Camera settings", "Permissions", "Legal & support", "Terms accepted".
- Splash: "Powered by DD TECH LABS HUB" at the bottom; first start goes Splash > Agreement > Home (ads + remote settings start only AFTER agreeing).
- Files home: GPS Camera tile (Android only for now) right of Apps, picture = camera with the Fyleon logo as lens (`assets/icon/gps_camera.png`, made by `tool/make_gps_assets.py`).
- Native (`tool/templates/MainActivity.kt` = committed copy): `takeRoute`/`routeReady` (widget + shortcut open the camera), `openUrl`, `saveImageToGallery` (MediaStore, album Pictures/Fyleon GPS Camera, EXIF date + GPS written into a COPY),
  `revokePermission` (Android 13+), `pinGpsWidget`. New `tool/templates/gps_camera/` (GpsCameraWidget.kt + layouts/drawables/xml/strings) copied by `patch_gps_camera()` in `tool/patch_android.py`
  (adds CAMERA, ACCESS_FINE/COARSE_LOCATION, optional hardware features, widget receiver, long-press shortcut).
- pubspec: `camera`, `geolocator`, `geocoding`, `sensors_plus`. RemoteSettings: `ads.gpsBanner`, `ads.gpsInterstitial`, `ads.gpsInterstitialEvery`, `ads.gpsInterstitialCooldown`, `gps.map`, `gps.weather`, `gps.tileUrl`. `AdService.tryShowInterstitial`.

### How the GPS Camera works (decisions)
- Camera plugin preview, tap focus + ring, pinch zoom + slider, exposure slider, AE/AF lock (button or long press), flash off/auto/on/torch (back camera), timer 3/5/10, grid, level, 4:3 / 16:9 / Full, last-photo thumbnail.
- Photo: JPEG from the camera is decoded ONCE, turned upright, centre-cropped to the chosen shape, the stamp is drawn, encoded ONCE (Maximum 95 / High 92 up to 4000 px / Balanced 88 up to 2560 px).
  If there is no stamp, no crop and no resize the camera file is used unchanged (no second compression). If the stamp cannot be drawn (memory) the user can keep the photo without the stamp.
- Review screen: Save / Retake / Share. Save writes to the gallery album and (option) the clean original exactly as the camera made it. Share sends the stamped picture WITHOUT hidden GPS data.
- Location: last known position at once (labelled "Last known location (N min old)"), live fix replaces it, manual location (labelled), "Getting location...", permission/service states. Nothing is invented: missing fields are left out.
- EXIF GPS is a separate switch from the visible stamp.
- Stamp: every field switchable + reorderable, own texts, map left/right + size, flag, width, spacing, text sizes, colours, see-through, radius, border, shadow, date/coordinate formats, presets (Classic / Compact / Map & details),
  saved templates, Reset. Drag with one finger, resize with two fingers while the editor is open. Default = bottom centre.
- Logo: small Fyleon logo + title by default; one confirmed rewarded ad removes it for 1 hour (expiry saved; capped at 1 h if the clock is moved back).
- Ads (GPS Camera only): persistent banner OUTSIDE the picture (never in a photo); ONE shared interstitial rule: due after 3 openings OR 3 saved photos, shown only after the review closes / the last photo is closed, 10 min cooldown, never on launch,
  while framing, saving or editing. Widget launches count as openings. Rewarded is separate and voluntary.
- Widget: camera icon with the Fyleon logo as lens, small + wide layout, one tap opens the camera, `updatePeriodMillis=0` (nothing runs in the background). Same action from the long-press shortcut. Settings can ask the launcher to pin it.
- Camera, GPS and sensors stop when the app goes to the background.

### Honest limits (tell the owner)
- Not compiled: expect a few compile errors. The camera, GPS, widget, saving and permission switches MUST be tested on a real phone.
- HDR / night mode are NOT offered (the `camera` plugin cannot switch them reliably). The shutter sound is the phone's own and cannot be muted by an app. Compass = MAGNETIC north.
- JPEG encoding uses the Dart `image` package in an isolate: slower than a native encoder (a 12 MP photo may take a few seconds). Possible later upgrade: native Bitmap.compress.
- Altitude 0.0 from the phone is treated as "unknown" (the phone reports 0.0 when it has none).
- Map = OpenStreetMap standard tiles (attribution drawn on the map, real User-Agent, 7 day cache): fine for light use; for many users switch to a paid tile provider with `gps.tileUrl`.
- Weather = Open-Meteo, whose FREE plan is NON-commercial. It is OFF by default (`gps.weather`). Before switching it on in a monetised app take a commercial plan or another provider.
- iOS / desktop: the GPS Camera tile is hidden (saving to the gallery is Android-only for now).
- Preview vs photo crop is exact only when the preview and photo have the same sensor shape (normal on most phones).
- Permissions page: Android never lets an app grant itself a permission. ON = Android question or Android page; OFF = Android 13+ switches it off when Fyleon is closed, older Android opens the app settings page.
- The first-start agreement appears ONCE per phone (also once for people who already had the app). To ask again after a real change of the documents raise `legalVersion` in `legal_state.dart`.

### Next steps (session 20 view)
1. Android Build (debug) with this ZIP; paste the failing part of the log (compile errors are likely).
2. Phone test list: agreement appears once and never again; splash credit; GPS Camera tile in the 8th slot; camera permission then location permission; preview + tap focus + pinch; stamp editor (drag / resize / fields / colours / reset);
   photo saved in Pictures/Fyleon GPS Camera with the stamp; EXIF GPS shown in a gallery app (and gone when the switch is off); logo reward hour; widget (add, tap opens camera, also when Fyleon is closed); long-press shortcut;
   Permissions page switches; Legal & support links open the website; offline photo (no address / no map); airplane mode + indoors (last known / manual).
3. Owner: check the website pages match what the app does (camera + location are now used; privacy / data-safety / permissions pages should mention GPS Camera: camera, location, map tiles, optional weather).
4. Play Console: declare CAMERA + location (foreground only) in Data safety; Advertising ID already declared.
5. Later: native JPEG encoder, HDR via CameraX extensions (own channel), true-north compass, GPS Camera on iOS.

## Session 19: Format Packs (owner: "make the download page") - code written, NOT compiled
Build #55 (session 18b) PASSED: release APK + AAB built. Only test failing: `session18_test.dart: documents rtf`. Cause: the TEST file, not the
parser: the Python script that wrote the test turned `\u8364` into the character U+8364 (a Chinese sign) instead of keeping the RTF escape.
Fixed in the test (a Python port of the parser gives the expected "Cafe" + euro line). Expect "All tests passed" now.
New (see FORMATS_BLUEPRINT.md "STATUS (session 19)", SECURITY.md "Format Packs"):
- `lib/features/packs/` (page, manager, models, Ed25519 verifier), Settings > Appearance > "Format Packs", Inspector "Format Packs" button.
- Native `isWifi` (MainActivity) for "Wi-Fi only".
- `packs/catalog-extra` (first real data pack), `tool/build_packs.py`, `.github/workflows/packs-key.yml`, `.github/workflows/build-packs.yml`, `config/packs.json`.
- Tests: `test/session19_test.dart` (RFC 8032 vectors, a list signed by build_packs.py with a throw-away key, entry / file rules, catalog merge).
### OWNER SETUP (once, all on github.com from the phone)
1. Create a new **public** empty repo, e.g. `fyleon-packs` (the Fyleon repo is private: phones cannot download from it).
2. Give the `PUSH_TOKEN` fine-grained token: on **Fyleon** = Contents read/write + **Secrets read/write**; on **fyleon-packs** = Contents read/write.
3. Actions > **Packs key** > Run (packs_repo = `darshandpatel63-prog/fyleon-packs`). It saves the secret `PACKS_SIGNING_KEY` and commits `config/packs.json`.
4. Actions > **Build packs** > Run. It publishes release `packs-latest` (packs_index.json, .sig, catalog-extra-1.zip) in fyleon-packs.
5. Build the app again (Android Build), open Settings > Format Packs > "More file types (catalog)" > Get.
Without steps 1-4 the page still works and shows built-in + inspect-only families, with the message "Format Packs are not set up yet".
### Next steps (session 19 view)
1. Android Build (debug or release) with this ZIP; send the Summary "Failed tests" part if any.
2. Owner setup 1-5, then test Get / Pause / Get again (resume) / Delete / Delete all / Wi-Fi only on mobile data.
3. Then F3: a WASM runtime (needs a decision: pure-Dart interpreter vs. a package) for the first W pack (SQLite read-only or DXF).

## Session 18b (build #53 fix)
- Build #53: compile error `model3d_viewer.dart`: `PointMode` / `Vertices` not defined (dart:ui types are not exported by material). FIX: `import 'dart:ui' as ui;`
  and `ui.PointMode`, `ui.Vertices`, `ui.VertexMode`, `ui.BlendMode`. Analyze + Test steps had run (Test: 128 passed, 2 failed - names not visible).
- `android.yml`: Test now uses `--reporter expanded` and a new step "Failed tests (summary)" writes failing test names + Expected/Actual to the run's
  Summary page. NEXT: owner sends a screenshot of that Summary section; fix those 2 tests.

## Session 18: Formats (owner: "read FORMATS_BLUEPRINT.md, make all formats deeply readable, adjust ads for them") - code written, NOT compiled
Honest scope: the blueprint lists ~600 extensions; "deep" viewers for all of them in one session is impossible (many need native engines or packs).
Done: blueprint step **F0** for every format + 18 **R2 viewers inside the core** (pure Dart, no new packages). See FORMATS_BLUEPRINT.md "STATUS".
- `lib/features/formats/` (new folder): catalog (597 extensions, 26 families, level + viewer + note), magic detection, header facts, router,
  Inspector, shared scaffold/loader, Supported formats screen, `parsers/` (csv, tree, pim, mime, geo, mesh, font, cert, doc), `viewers/` (table, tree,
  doc + notebook, contacts + calendar, mail, geo, 3D, fonts + certs + subtitles + decoded pictures + comics).
- `ViewerScreen` calls `routeByFormat()` first (after "Open as preview"); unknown files and the old "unsupported" screen now open the Inspector.
  Ambiguous extensions (.ts, .vhd, .key, .nc...) are checked by content (MPEG-TS -> video player, binary -> Inspector).
- `file_kind.dart`: more image (heic, heif, avif, jfif), audio (m4b, amr, midi, aiff, wma...), video (mts, m2ts, mpg, flv, wmv...) and text extensions.
- JSON now opens as a tree (button "Text / edit" = the old text viewer/editor). CSV opens as a table.
- Ads: `FormatScaffold` shows ONE banner under list/table viewers (remote `ads.viewerBanner`, default on); no banner on comics / pictures / 3D;
  the file-close interstitial applies as before (MONETIZATION.md).
- Settings > Appearance: "Supported formats".
- Tests: `test/session18_test.dart` (catalog, magic, hex, PE/ELF/torrent/safetensors facts, CSV, JSON/XML tree, vCard 3.0 + 2.1 QP, iCal, MIME
  multipart + encoded words + safe HTML, GPX/KML/GeoJSON, OBJ/STL, RTF, flat ODT/ODS, FB2, Jupyter, font name table, a real openssl X.509 certificate).
  Cert parser logic was cross-checked with a Python port on that certificate (found + fixed a UTCTime year bug before shipping).
- Risks for the first build: `firstOrNull` / `.indexed` (Dart 3 core), `Color.r` / `toARGB32()` (new Flutter colour API), `XmlElement.getAttribute(namespace:)`,
  `img.encodePng(level:)`, `Vertices.raw` / `drawRawPoints`, `HighlightView` language names.
- NOT done (next): Format Packs page + downloads (F1-F2), SQLite browser, 7z/RAR (archive-plus), RAW previews, MOBI/AZW, legacy DOC/XLS/PPT, DWG/STEP,
  map tiles for GPS, WOFF2, charset detection for old Cyrillic FB2/VCF (windows-1251 shows as latin1).
## Next steps (session 18 view)
1. Run "Android Build" debug. If Analyze/Test fails, send the log (test failures block the APK).
2. Phone test with real files: CSV, JSON, XML, ODT, ODS, RTF, FB2, .ipynb, .vcf export, .ics export, .eml (Gmail "Download message"), GPX from a
   sports app, STL/OBJ, a .ttf, a .crt, .srt, .cbz, TIFF/PSD, HEIC; unknown files -> Inspector (hashes, hex, Open as). Screenshots of anything wrong.
3. Then: Formats F1-F2 (Packs page) or SQLite browser, or Gallery v1 - owner decides.

## Session 17: Video v3.1 (owner: "start v3.1, add all video features, check if bass / equalizer really work")
Owner first sent a CI screenshot of the session 16 build: Analyze, Test and Build APK (debug) PASSED (session 16 code compiles). Only
`actions/upload-artifact` failed ("Artifact storage quota has been hit"). Session 16b: `.github/workflows/android.yml` no longer uploads artifacts;
the APK always goes to a GitHub release (draft by default on manual runs, input `draft_release`; tag pushes stay drafts; debug = pre-release).
Then v3.1 (code written, NOT compiled/run):
- **Sound effects were UI only** (see VIDEO_V3_PLAN.md 11.1): effects attached only in `onAudioSessionIdChanged`, which ExoPlayer never fires for its
  constructor session. Kotlin: new `FxChain` class (Media3Engine.kt) used by FyPlayer (attached in init) and by `sessionFx` / `sessionFxRelease`
  (audio-only mode through just_audio's `androidAudioSessionIdStream`). Priority 1000, `hasControl()` reported. Dart fetches `fxInfo` after create.
  `MODIFY_AUDIO_SETTINGS` + `WRITE_EXTERNAL_STORAGE (maxSdk 28)` added in `tool/patch_android.py` and the committed manifest.
- **HW / SW decoder** chip (top bar) + setting `decoder` (JSON `dec`): `create` gets `decoder`, SW = `MediaCodecSelector` sorted software first;
  `AnalyticsListener` sends real decoder names (`decoder` event -> `FyController.decoderUse`, `DecoderUse.chip`). Standard player = "STD".
- Double tap adds up (`accumulateSkip`), clock + battery (`NativeBridge.battery()`), fine speed slider, sleep "Custom time", stale texts in Video details fixed.
- Tests: `test/session17_test.dart`.
## Next steps (session 17 view)
1. Run "Android Build" (debug) with this ZIP; APK is in Releases. Send the log if it fails (risks: VIDEO_V3_PLAN.md section 10).
2. Phone test: Sound & picture > Equalizer preset / Bass / Boost -> the sound MUST change; Video details shows "Sound effects: working on audio session N".
   Audio only (headphones button) + leave the app -> effects still on. HW/SW chip: switch on a video, Video details shows the decoder name.
   Plus the session 16 list (VIDEO_V3_PLAN.md section 8).
3. Then v3.2 (in-app mini player, network streams) or Gallery v1 - owner decides.

## Session 16: Video v3 (owner sent 2 screen recordings: Fyleon replay bug + MX Player) - code written, NOT compiled/run
Plan: `VIDEO_V3_PLAN.md` (what MX shows vs Fyleon, rules, test list, risks). Done:
- **Replay button bug** (recording `1000139938_1.mp4`): after the end, seeking back kept the big "Play again" button, and while playing again it sat on top of
  the pause button. Fix: `_seekTo` leaves the ended state (`replayStillShown()` in video_models, tested); with controls visible the centre button itself
  shows replay; the big replay layer only while controls are hidden; the sleep "stop after this video" path now also shows the controls.
- **Pop-up window like MX** (auto PiP on Home, video's own aspect ratio): native `setPip` (Android 12+ `setAutoEnterEnabled`, Android 8-11 `onUserLeaveHint`),
  RemoteAction buttons prev / play-pause / next -> broadcast (non-exported receiver) -> `pipControl` -> Dart `NativeBridge.onPipControl`. X closes = pause + save.
  Setting "Pop-up window when I press Home" (default on). Fallback to the v1 background rule after 1.5 s if Android did not open the window.
- **Interstitial like MX**: `AdService.onVideoClosed(watched)`: after leaving the player, >= 30 s watched, every 2nd exit, >= 180 s gap; remote keys `ads.videoInterstitial*`.
  Never in background / PiP. The file-close interstitial skips the same exit (5 s window).
- **MX extra features**: quick tools row (scrolling, under the top bar) + Customise tools sheet (tick + drag + Reset), Mute (`setVolume` added to both engines + Kotlin `volume`),
  A-B repeat (`AbLoop`, tested), Night mode overlay, Mirror + Vertical flip (Transform), Screenshot (native `videoFrame` -> Pictures/Fyleon PNG), speed sheet.
  New files: `lib/features/video/video_tools.dart`. Settings fields: `autoPip`, `quickBar`, `tools` (JSON keys `pip`, `qbar`, `tools`; old settings keep defaults).
- **Open as preview** (owner request): `lib/features/preview/preview_prefs.dart` + Settings > Appearance > "Open as preview" (`settings/open_mode_screen.dart`):
  HTML (html/htm), SVG, Markdown, each its own switch + "Preview first for all". Default = code first. On = `ViewerScreen` opens `PreviewScreen(codeItem: ...)`
  with a "Code" app-bar button + floating "Code" button (opens the code viewer with Edit; coming back rebuilds the preview). Android/iOS only.
- **Shared files only inside Fyleon (owner bug)**: two causes found and fixed:
  (1) "Share / Send to Fyleon" copied the file only into Fyleon's cache -> now ACTION_SEND/SEND_MULTIPLE also publish a copy to `Download/Fyleon/Shared` via MediaStore
  (`publishToDownloads` in MainActivity) and Fyleon opens that public file (cache copy deleted). "Open with" (VIEW) stays a cache copy (only viewing).
  (2) Dash received files went to the app's private folder when All files access was off -> `dashPublish()` (dash_state.dart) copies them to `Download/Fyleon` and deletes the
  private copy; with All files access they were already public and are now announced to the gallery (`scanFiles`). Old files already in the cache are NOT moved.
- **Battery / lag**: `lib/core/perf/power_manager.dart` (installed in main): image cache 64 MB (16 MB in background, cleared on memory pressure), Battery saver Auto/On/Off
  (Settings > Appearance; Auto follows Android's battery saver via native `isPowerSave`) -> no list entrance animations + short page transitions;
  video thumbnails wait on a signal instead of a 400 ms polling loop and never run in the background.
- Native (`tool/templates/MainActivity.kt` = `android/.../MainActivity.kt`): `setPip`, `saveToDownloads`, `scanFiles`, `videoFrame`, `isPowerSave`, `onUserLeaveHint`, PiP receiver.
  `Media3Engine.kt`: `volume`.
- Tests: `test/session16_test.dart` (replay rule, A-B, tools, settings JSON, exit-ad rule, remote keys, preview rule, battery rule).
- Honest: nothing compiled here (no Flutter SDK, Google storage blocked). Mirror/flip on the quality engine's SurfaceView may not apply on some phones (see plan section 10).

## Next steps (session 16 view)
1. Upload ZIP -> "Android Build" debug. If it fails, send the log (suspects: Kotlin RemoteAction / ContextCompat.registerReceiver / MediaStore, Dart switch/case syntax).
2. Device test list = `VIDEO_V3_PLAN.md` section 8 (replay, pop-up wide + tall, X/full screen, tools on both engines, screenshot in Gallery, exit ad, Battery saver),
   plus: Share a file from WhatsApp/Gallery to Fyleon -> it must be in Download/Fyleon/Shared; Dash receive without All files access -> Download/Fyleon;
   Settings > Open as preview: SVG on -> tap .svg = preview + Code button.
3. Then Gallery v1 (FULL_FEATURE_PLAN.md 5.4), video v3.1 (HW/SW decoder chip, in-app floating player).

## Session 15: Video v2 (owner: "video works now; v2, 6K, better quality, better audio, delete the playback log, give me the v2 plan")
Owner's test showed v1 works (the Stack fix of session 14). New: `VIDEO_V2_PLAN.md` (the complete plan: architecture, limits, quality, audio, UI, settings, test list, risks, roadmap). Code written, NOT compiled/run:
- **Playback log deleted** (log lines, Copy button, status line, lifecycle log, their settings). Odd language tags such as "```" are hidden (`cleanLang`).
- **Quality engine** = native Media3 ExoPlayer (`tool/templates/Media3Engine.kt`, copied by `patch_android.py`, dependency `androidx.media3:media3-exoplayer:1.5.1` ONLY so all media3 parts stay on one version).
  Picture = native SurfaceView in a hybrid-composition platform view (TextureView only while a picture enhancement is on); Flutter draws the controls on top.
  Both engines sit behind `FyController` (`lib/features/video/engine/`): `NativeFyController` (quality) and `VideoPlayerAdapter` (the v1 `video_player`, kept as safety net).
  AUTOMATIC FALLBACK to the standard player at the same position when the quality engine is missing/fails, draws no first picture within 6 s, or reports an error while playing.
  Setting Settings > Media > Video player > "Quality engine (recommended)", default on.
- New in the player: **Sound & picture** sheet (audio track + picture stream choice, picture size limit, picture enhancement Original / Auto / Vivid / Cinema / Bright / Custom, Smart sound, volume boost up to +12 dB, equalizer with the phone's presets and bands, bass boost, surround feel, skip silence);
  **subtitles inside the video** (text tracks); **Picture in picture** (More menu, Android 8+, `supportsPictureInPicture` added by the patch script, `pipChanged` event; no audio hand-over while PiP);
  decoder **size check** (biggest picture each decoder can do -> notice for 6K/8K when the phone cannot) and HDR shown in details.
  Enhancement on the standard engine = `ColorFiltered`; on the quality engine = GPU colour matrix on a TextureView.
- Tests: `test/video_v2_test.dart` (colour matrix, smart sound, equalizer pass-through, tracks, languages, error texts, decoder sizes).
- HONEST: real sharpening/denoise/AI upscaling, FFmpeg software decoders (DTS/TrueHD...), picture subtitles (PGS), audio delay, chapters are NOT included (plan section 12). 6K/8K depends on the phone's decoder.
- First-build risks: Kotlin against Media3 1.5.1 (`Player.Listener`, `TrackSelectionOverride`, `Equalizer`/`BassBoost`/`Virtualizer`/`LoudnessEnhancer`), `PlatformViewFactory` signature, `engine.platformViewsController.registry`, `onPictureInPictureModeChanged`, Dart `PlatformViewLink`/`AndroidViewSurface`. Send the CI log if the build fails.

## Next steps (session 15 view)
1. Build debug, install, run the 10-point device list of `VIDEO_V2_PLAN.md` section 10 (screenshots of anything black / laggy / silent; "Video details" shows engine, decoder, biggest size).
2. If the quality engine misbehaves on the phone: switch it off in settings (standard player = v1) and send the details screenshot.
3. Then Gallery v1 (FULL_FEATURE_PLAN.md 5.4).

## Session 14: THE black video screen: found and fixed (owner sent the repo ZIP + the b45 debug APK)
Checked first: the owner's repo = my code (only pubspec.lock differs: the CI added the session-8 packages), the APK b45 contains the session-13 code (status line, decoder check strings), so the black screen was NOT an old build.
Root cause: in `video_player_screen.dart` the full-screen layers were in a plain `Stack`. A Stack shrinks to its non-positioned children, and my "show nothing" widgets (`SizedBox.shrink()` from the resume banner,
the subtitle layer, the notice layer) are non-positioned and 0 x 0. Inside a Scaffold body (loose constraints) that makes the Stack 0 x 0, so the picture, the controls and the gesture detector all had zero size:
black screen, sound still plays, nothing reacts. (Flutter rule in RenderStack: with non-positioned children the size = the biggest child, not the biggest constraint.) The old player had a real non-positioned child, so it worked.
Fix: new `lib/shared/widgets/full_screen_stack.dart` (`SizedBox.expand` + `Stack(fit: StackFit.expand)`), used by the video player, and also by the PDF and PowerPoint viewers (their Stack had the same risk).
`test/layout_test.dart` documents the bug (plain Stack = 0 x 0) and proves FullScreenStack fills the screen.
RULE for the future: never use a plain Stack for a full-screen layer; use FullScreenStack (or only Positioned children).
Reverted guesses of sessions 12/13 that were not the cause: the Impeller opt-out is OFF again (default renderer; config `"features": {"impeller": false}` still allows the old renderer). Kept because they are harmless or useful:
safe thumbnails, decoder diagnostics, stall watchdog, playback log, status line, sleep timer, frame step, window changes (hide system bars, rotation) now opt-in.
Next: test the player again. Then Gallery v1. Media3 engine only if a real decoder/engine problem shows up in the log.

## Session 13: black screen in the video player (owner: "black screen, sound plays, no buttons, gestures do nothing")
Reading of the problem: audio plays but NOTHING of Flutter's UI (controls, HUD) is visible or reacts = the whole Flutter picture is blank while the player route is open; after Back the app is fine.
In sessions 11/12 the player changed the WINDOW when it opened (hide system bars = `SystemUiMode.immersiveSticky`, rotation lock = `setPreferredOrientations`, keep-screen-on); the old player that worked changed nothing.
Window/surface changes right when a video texture is created are a known way to blank the Flutter surface on some phones (Impeller/Vulkan). NOT proven; no phone here.
Changes (code written, NOT compiled):
- The player no longer changes the window by default: `immersive` OFF, `orientation` = new value `system` (do not touch rotation), both only done when the owner turns them on in Settings > Media > Video player;
  on exit only what was changed is undone. The Rotate button still works (explicit tap).
- Impeller opt-out in the manifest by default (`io.flutter.embedding.android.EnableImpeller=false`, added by `tool/patch_android.py`; config `"features": {"impeller": true}` switches it back on). If Flutter ignores the flag nothing happens.
- Always-visible small status line on the picture ("playing 0:12 720x1600"), setting "Show a small status line", plus app lifecycle events in the Playback log.
  Reading it: status line visible + picture black = the video surface is the problem; status line NOT visible = Flutter is not drawing at all.
- Tests: `test/video_test.dart` checks the new defaults.
If it is STILL black after this build: send (1) whether the status line is visible, (2) the device model + Android version, (3) the Playback log (More > Video details > Copy).
Next engine idea (not built): a native Media3 player in its own Activity (no Flutter texture at all) with audio/subtitle track menus, PiP and speed; it would also be the "v2" the owner asked for.

## Session 12: video player regression fix (owner screen recordings of the new vs the old app)
Evidence (two recordings): the OLD app plays `screen-20260503-184423.mp4` fine; the NEW app (session 11) shows a black screen for 7+ seconds, no controls, the library thumbnail never appears
and the duration badge only after ~15 s; the saved resume bar shows the video position still moved (~4 s) = it was playing but the picture was black / the phone lagged. The old app never touched
`MediaMetadataRetriever.getFrameAtTime` (hardware decode for thumbnails) and had no overlay over the picture.
Most likely cause (NOT proven; no phone here): my new library thumbnails + info calls fought the phone's video decoder / media framework (also while the screen recorder uses an encoder), plus the new full-screen
overlay and ClipRect/Transform around the video texture. Fixes (all code written, NOT compiled):
- Native: thumbnails now ONE at a time on a low-priority thread; the system's own thumbnail first (`ContentResolver.loadThumbnail` through MediaStore, Android 10+), our own frame decode only as a last
  resort in a separate thread with a 4 s limit, and no new decode is started while an earlier one is stuck. `videoInfo` has its own pool and no longer scans the frame count (fps now from the track).
- Dart: thumbnail jobs wait while a player is open (`VideoThumbCache.paused`), 8 s timeout, failed ones are not retried in the session; setting "Show pictures of the videos in the library" (default on) to switch them off.
- Player: nothing wraps the picture in the normal case (no ClipRect/Transform, like the old player); the controls are removed completely (no opacity layer) while hidden and cached with a RepaintBoundary;
  the extra native calls (details, subtitles search) start 1.5 s AFTER the picture.
- Honest diagnostics (v2 part that works on the current engine): decoder check per codec (`MediaCodecList`): banners "this phone has no decoder for H.265 / software decoding may lag / no sound: AC-3 not supported",
  a stall watchdog (playing but the position does not move for 6 s -> card with Try again / Open with another app / Details), "Playback log" with Copy button in the details sheet, decoder names in the details.
- Small v2 extras: sleep timer (15-90 min or after this video), previous/next frame (More menu).
- NOT done (decision): the Media3 engine (audio-track + embedded subtitle choice, PiP, software decoder pack). Swapping the engine while a regression is being found would hide the cause; if the black screen / lag
  remains after this build, the log + decoder lines tell us whether it is the engine (then Media3 is the answer) or the phone's decoder.
- Tests: `test/video_test.dart` gets the thumbnail switch + decoder report test.

## Next steps (session 12 view)
1. Build debug, install, open the library (thumbnails should appear one by one or the system ones at once), play the 5.9 MB and the 19 MB videos and a big/HEVC file. If anything is black/laggy:
   open Details (More menu > Video details) and send a screenshot of the decoder lines + the "Playback log".
2. If it plays well: Gallery v1. If not: decide Media3 engine (needs the log first).

## Session 11: Video player v1 (code written, NOT compiled/run; the owner tests on the phone)
Plan source: `FULL_FEATURE_PLAN.md` 5.3 (v1 on the existing `video_player` engine). New folder `lib/features/video/`:
- `video_player_screen.dart`: full-screen player (replaces the old `_VideoPane`; `media_player_screen.dart` now only plays AUDIO itself and hands videos to `VideoPlayerScreen`).
  Controls: play/pause, seek bar (tap right time = remaining/total), skip back/forward (5/10/15/30 s setting), previous/next video of the same folder
  (queue sorted like the owner's Sort), repeat off/all/one, shuffle, speed 0.25x-3x, aspect modes (Fit, Fill, Stretch, Original, 16:9, 4:3), rotate button,
  lock (hold the lock button to unlock; back button blocked while locked), controls auto-hide, immersive full screen, keep screen on.
  Gestures (all optional in settings, all have buttons): swipe left/right = seek with preview (applied on release), left/right half vertical = brightness / volume
  (swap with left-handed layout), pinch zoom + drag to move, double tap left/right = skip, double tap middle = play/pause, hold = 2x (rate configurable), tap = controls.
  Subtitles: own parser for SRT / WebVTT / ASS-SSA (tags removed, Unicode), auto-load of `movie.srt`, `movie.en.srt`... next to the video, "choose file", delay +-100 ms / +-1 s,
  size, colour, outline, dark background, bottom height, Latin-1 switch for old files; choice + delay remembered per video.
  Resume: remembered per video (auto / ask / never, default auto with a "Resumed at ... Start over" banner); finished videos restart from 0.
  "Audio only" button + automatic hand-over to the audio engine when the app is left (kept from session 8; notification controls).
  Details sheet (container, resolution, fps, bitrate, every video/audio/subtitle track via MediaExtractor), playlist sheet, honest error screen
  ("this phone could not play H.265 + AC-3..." + [Open with another app] [Details] [Next video]); 0-byte file message. NO ads on this screen.
- `video_library_screen.dart`: Files home > Videos tile now opens it. Tabs All / Folders / Recent / Favorites, search, sort (the app-wide Sort sheet), list/grid, chip "Large (500 MB+)",
  folder filter chip, thumbnails + duration badge + watched progress bar, long-press multi-select (favorite, share, Dash, remove from history, Trash with confirm), banner + native ads (list view).
- `video_settings_screen.dart`: Settings > Media > Video player (playback, gestures, subtitles, thumbnail cache size + clear, clear watch history, reset).
- `video_models.dart` (pure: settings, history record, resume rule, gesture/aspect/pan math, queue order, sidecar finder, codec names), `subtitle_parser.dart` (pure), `video_prefs.dart`
  (settings + history in SharedPreferences, newest 300), `video_thumbs.dart` (thumbnail cache: memory 60 + disk limit 64 MB, info cache, `VideoThumb` widget).
- Native (`tool/templates/MainActivity.kt`, also copied under android/): `videoInfo` (MediaMetadataRetriever + MediaExtractor), `videoThumb` (frame at ~10%), `setBrightness`/`getBrightness`
  (window brightness only, restored on exit), `getVolume`/`setVolume` (media stream, no popup), `keepScreenOn`.
- Tests: `test/video_test.dart` (subtitles incl. Windows line endings/BOM/UTF-16, gesture + aspect + pan math, settings JSON + clamping, resume rule, history trim, queue, sidecars, labels, library grouping).
  Subtitle test expectations were cross-checked with a Python port of the parser.
- NOT in v1 (honest): choosing an embedded audio track or embedded subtitle track, Picture-in-Picture, frame-step, chapters, software decoders for AVI/WMV/FLV etc. (need the v2 engine: Media3 plugin or optional pack),
  `.sub/.smi` subtitles, sort by duration, "ask only after a long gap", sleep timer, network streams, video editing tools. Unsupported codecs show the honest error screen instead.
- Risk list for the first build: `video_player` API use is unchanged; new `ListenableBuilder`, record destructuring, `Slider.onChangeStart`; Kotlin `MediaExtractor/MediaMetadataRetriever` calls.

## Next steps (session 11 view)
1. Run "Android Build" > debug, install, and test the video player: MP4 H.264, MKV, HEVC, a big file; all gestures; subtitles (.srt in Gujarati/Hindi, delay, size); resume; next/previous/repeat/shuffle;
   aspect + zoom; lock; rotate; audio-only + leaving the app; library tabs/thumbnails/selection; settings; an unsupported file (error screen) and a 0-byte file. Send screenshots/log of anything wrong.
2. Then **Gallery v1** (FULL_FEATURE_PLAN.md 5.4), then Format Packs F0-F3 (FORMATS_BLUEPRINT.md), then Music v1.

## Session 10 (docs only, no code changed)
- Owner supplied `Fyleon_All_File_Formats.md` (26 categories) and `Fyleon_Feature_Specs.zip` (8 specs: master, video, image, music, file manager/archive, PDF/Office/eBook, code/data/3D, roadmap/QA).
- Two new docs for the repo root: **`FORMATS_BLUEPRINT.md`** (read levels R0-R4, three tiers, on-demand **Format Packs** system + Settings page design, store-policy limits, category-by-category plan, build steps F0-F6) and **`FULL_FEATURE_PLAN.md`** (all features + UI wireframes per module, phases P0-P6, next work order).
- Key decision recorded: packs are kind D (data), W (sandboxed WASM, bytes in/out) or N (native). Native/dex code must NOT be downloaded on Google Play; pack downloads need a PUBLIC repo/release location (no tokens in the app); check Amazon's rule too.
- Owner state: v0.8.0 APK (session 8) is installed and running; Usage access toggle was "restricted setting" (APK installed outside a store): App info > menu > Allow restricted settings.
- **NEXT (owner request): Video player v1, then Gallery v1** (see FULL_FEATURE_PLAN.md 5.3 and 5.4), then Format Packs F0-F3, Music v1.

## Session 9 (owner: store submission prep - ads + build variants)
- Real AdMob ids (owner gave them) are now in `config/fyleon_config.json` (android: appId, banner, interstitial, rewarded, native,
  rewardedInterstitial, appOpen). The last two are stored for later; the app does not show those formats yet.
  Package name: `com.fyleon.app`. Ad unit ids are NOT secrets.
- **Build decides the ads** (`AppConfig.adsMode` via `--dart-define=FYLEON_ADS=live|test`, plus `FYLEON_ADS` env for `tool/patch_android.py`
  which sets the AdMob app id in the manifest): release = REAL ads (config `useTestAds` ignored), debug = TEST ads. Settings > About shows which.
  `AppConfig.fromJson` is pure + tested (`test/ads_mode_test.dart`, also checks the config file really has real ids).
- `.github/workflows/android.yml`: Run workflow asks **build_variant = release | debug** (+ draft_release).
  release = real ads, signed APK + AAB (`Fyleon-<v>-b<N>-release.apk/.aab`); fails if real ids are missing/test ids, or if the signing secrets
  are missing (never signs a real-ads app with the debug key). debug = `flutter build apk --debug` with test ads, one APK, no AAB, marked pre-release.
  Both variants are NOT built together (would double the time). Branch pushes no longer build by themselves; a `v*` tag builds a release.
  Secrets used (already set by the owner): ANDROID_KEYSTORE_BASE64, ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS, ANDROID_KEY_PASSWORD.
- `import-zip.yml` no longer starts a build automatically (the owner chooses release/debug). Workflow files in a ZIP are only imported when the
  secret PUSH_TOKEN exists, otherwise paste `.github/workflows/android.yml` and `import-zip.yml` by hand once.
- Not verified here: the workflow itself ran nowhere (YAML parsed + patch script tested in both modes only); session 8 code is still uncompiled.
- Honest notes for the owner: Fire tablets without Google Play services show no AdMob ads; never click own LIVE ads; AdMob needs the Amazon store link
  after approval (RELEASE_CHECKLIST B3).

## Next steps (in order)
0. (Session 10) Start Video player v1 + Gallery v1 per FULL_FEATURE_PLAN.md; then F0-F3 of FORMATS_BLUEPRINT.md.
0. (Session 9) Run Android Build > debug first (checks that the session 8 code compiles, test ads), then release for the Amazon Appstore.
1. Owner uploads the ZIP -> run "Android Build". Expect compile errors in the new code (never compiled). Likely suspects:
   `just_audio_background` / `mobile_scanner` Gradle or version problems, `pdfrx` PdfViewerParams.onPageChanged signature,
   `image` package call signatures, `MediaItem` export. Send the failing log; also run "Android Smoke Test" (app must still start).
2. Device test list: dock above nav buttons; Recent > See all; swipe pictures; Settings > Viewer toolbar changes the bars; photo editor;
   PDF "3/52" pill; PPTX all-slides; Apps (allow Usage access, sizes, selected cache total, guided clear, "all at once" dialog);
   audio in background + notification; video "Audio only" + leave app; Dash between two phones on the same Wi-Fi and on a hotspot
   (QR, code, list, 2+ receivers); ads on Dash/Apps screens.
3. Dash phase 2: Nearby Connections (Google Play services, Bluetooth + Wi-Fi Direct, works with NO common network, Android only),
   key-based encryption (key inside the QR), resume, iOS/desktop checks, Wi-Fi QR for LocalOnlyHotspot.
4. Viewer toolbar for EPUB + archive viewers; lens/OCR button (ML Kit) for images; free-hand crop.
5. More ideas from other file managers: pinned folders/bookmarks, duplicate finder, large-files cleaner, colour tags, dual pane /
   tabs on tablets and desktop, Quick-Look-style preview (long-press), compress to ZIP, multi-select everywhere.
6. Older list: Real AdMob ids (owner), privacy policy, Firebase Remote Config, Play internal testing, AI Vault, Drive backup, create
   PDF/DOCX/XLSX/PPTX/EPUB, git in the editor.

## Older next steps (kept for history)
0. (Session 4) Upload ZIP -> Android Build. Expect possible compile errors in the new code (editor, preview, EPUB paginator,
   PPTX parser, file manager); fix from the log. Then device test: file manager (create/rename/copy/move/delete), editor,
   web preview (Phone/Tablet/Desktop), EPUB page flip, PPTX rendering. Report what looks wrong with screenshots/video.
0b. Planned next features: project/tabs workspace, search & replace, console in preview, create PDF/DOCX/XLSX/PPTX/EPUB,
    Open With Fyleon, text selection in EPUB reader, Markdown split view, ZIP extract/create.
1. (done) Owner creates the GitHub repo, uploads this ZIP's content, runs workflow "Android Build".
2. If the build fails: owner sends the failing step's log; fix and re-zip. (Possible: pub version conflict,
   plugin/Gradle (AGP 9) errors, API changes in file_picker 12/13 or google_mobile_ads 9.x.)
3. Install the APK on a phone; test each viewer with real files; write the bug list below.
4. Owner decision pending: enable all-files access (`allFilesAccess: true`)? Needs Play Console declaration
   and strict review. Default stays OFF (picker only).
5. Add "Open with Fyleon" (Android intent filter + native handoff) so files from other apps open in Fyleon.
6. (done in session 9) Real AdMob ids are in the config; the release build uses them.
7. Firebase Remote Config (keep the GitHub JSON as fallback), then Play Store internal testing.

## Decisions made (do not re-ask)
- App name Fyleon (owner still must check Play/App Store/trademark availability).
- Flutter pinned to 3.47.x in CI (Material imports are deprecated in the Fall 2026 stable; migrate later with
  `dart fix --apply --code=migrate_design_widgets` and add `material_ui`).
- State management: Riverpod 2.x (`Notifier`). No Firebase yet.
- Premium theme unlock = 24 hours per rewarded ad (remote-configurable). Desktop (no ads) = all themes open for now.
- Signing: not in Gradle. CI signs the AAB (jarsigner) and APK (apksigner) from GitHub Secrets.
- Browse tab / all-files permission is OFF by default (Play policy).

## Known limitations / bugs
- (Session 16) Session 16 code is uncompiled. Files shared to Fyleon BEFORE session 16 stay in its cache (not moved). "Open with" files are still cache copies.
  Video exit interstitial uses the same interstitial unit; the pop-up window needs Android 8+ and PiP allowed for Fyleon in Android settings.
- (Session 8) Nothing of session 8 was compiled or run. Dash data is not encrypted. Cache of other apps cannot be cleared silently (Android rule).
- (Session 8) App sizes/cache/last-used need the owner to allow Usage access; without it only APK sizes are shown.
- Picked files are cache copies on Android (picker); recents may vanish if the OS clears cache.
- Office viewer is text/table only; legacy .doc/.xls/.ppt and OpenDocument not supported.
- Archive listing: ZIP/JAR/APK/AAB/TAR/TGZ only (RAR/7z not yet). Max 200 MB.
- Text viewer: first 2 MB; highlighting only for files under 300 KB / 4000 lines.
- EPUB: no links/footnotes jumping, no search, no bookmarks yet.
- Banner uses fixed 320x50 (adaptive banner later).
- iOS/desktop folders do not exist yet (Phase 2).

## Owner to-do list
- GitHub secrets (optional until Play upload): `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`,
  `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`. See RELEASE_CHECKLIST.md. NEVER paste them in chat.
- Create AdMob account + app + 3 ad units; fill `config/fyleon_config.json` (no API keys there).
- Check app name availability; write a privacy policy (needed for AdMob + Play).
