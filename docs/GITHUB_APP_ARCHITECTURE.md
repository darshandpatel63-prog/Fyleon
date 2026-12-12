# GitHub integration architecture (session 46) - GitHub App + Device Flow

Status: CS6-A code written, **NOT compiled, NOT tested against a real GitHub account**. Nothing below is claimed as verified unless the "Verified" column says so.

## 1. Decision
Fyleon uses ONE GitHub integration: a **GitHub App** ("Fyleon") with **user access tokens** obtained by **Device Flow**.
Why not the old OAuth App: classic scopes are all-or-nothing (`repo` = every repository), tokens do not expire, and there is no per-repository choice.
Why a GitHub App: fixed fine-grained permissions, the user picks **All repositories** or **Selected repositories** at install time and can change it later, tokens expire after 8 h and renew silently with a refresh token (valid 6 months, single use).
Official docs checked (session 46): refresh needs `client_secret` "unless the user access token was generated using the device flow", so **no backend and no secret are needed**. To be confirmed on dotcom with a real login (Phase CS6-B).

## 2. What happens at runtime
1. Connect: app asks `github.com/login/device/code` (client_id only) -> shows code -> user types it on `github.com/login/device` -> app polls (interval, slow_down, expiry, cancel handled).
2. Result (`access_token`, `expires_in`, `refresh_token`, `refresh_token_expires_in`) is saved as **one JSON record** in Android Keystore (`github_credentials_v2`). Public data kept in SharedPreferences: only the login name.
3. Every API call goes through `GitHubApi` -> `GitHubAuthManager.validAccessToken()`: renews the token when less than 5 minutes remain. **One refresh at a time** (single-flight). The refresh token is single use, the new pair replaces the old one in one write. If GitHub issued a new pair but the write fails, the pair is kept in memory and written again first thing next time.
4. 401 from GitHub: refresh once and repeat the same request once (401 means "not processed", so no duplicate is possible). A second 401 means "connect again".
5. Timeout / connection loss / 5xx on a **change** (POST/PUT/PATCH/DELETE): NEVER repeated; `OutcomeUnknown` is raised so the feature checks the real state first. Reads (GET) are retried once.
6. No background service. Nothing runs at app start except reading local data.
7. "Connect again" is requested only when: refresh token expired (about 6 months unused), refresh token rejected (revoked / used / app removed), or no login stored. Reason text is shown.
Known narrow risk: if the app is killed after GitHub has rotated the refresh token but before the save finished, the old refresh token is dead and the user must connect again. The window is one local write.

## 3. URLs - never mix them
| Kind | Value | Used for |
|---|---|---|
| **Homepage URL** | `https://dd-tech-labs-hub.vercel.app/products/Fyleon/index.html` (live page checked in session 46) | Only shown on GitHub's app information page. Not used by login. |
| **Callback URL** | **none** (leave empty) | Native Device Flow has no redirect. A web callback is out of scope. No fake URL is ever entered. |
| **Device Activation URL** | `https://github.com/login/device` (given by GitHub in the code response) | Where the user types the code. |
| Setup URL | none | Optional page after installation; not used. |

## 4. Permission matrix (GitHub App, repository permissions)
| Permission | Level | Needed for | Verified |
|---|---|---|---|
| Metadata | read (automatic) | repo info, lists | docs |
| Contents | read & write | files, commits, branches, tags, releases, release assets, downloads | to verify per endpoint on a real account |
| Actions | read & write | runs, jobs, logs, artifacts, dispatch, cancel, re-run, enable/disable | to verify |
| Workflows | read & write | create/update files under `.github/workflows/` | to verify |
| Pull requests | read & write | list, create, review, comment, merge, close | to verify |
| Issues | read & write | issues, comments, labels, milestones | to verify |
| Repository creation | write | create repositories (new permission, GitHub changelog 2026-10-13; it appeared on the owner's real installation screen). Official text: the creating app is given access to the new repository. A community report says this may not hold for "generate from template" - Fyleon does not use templates and checks access after creating | owner's screen shows it granted; creation itself **to verify** |
| Administration | read & write | (rename, visibility, settings) and, in older docs, create repository (docs: "Administration (write)" for org repos; personal-repo creation to be verified), rename, visibility, description/settings | org: docs; personal: **to verify** |
| Checks | read | check runs of commits / PRs | to verify |
| Commit statuses | read | statuses | to verify |
| Deployments | read | deployment info | to verify |
| Environments | read | environment list | to verify |
Not requested now: Webhooks, Packages, Secrets, Security alerts (code scanning, Dependabot, secret scanning), Discussions, Projects, organization permissions, account permissions. Adding any later forces every user to approve a permission update, so they are added only with a real feature.
Runtime check: GitHub answers a 403 with header `X-Accepted-GitHub-Permissions`; `GitHubApiException.requiredPermissions` exposes it so the UI says exactly which permission is missing.
Important limits (honest): the app only sees repositories where it is **installed** (even if the user owns more). A repository created through Fyleon is visible to it only if the installation is "All repositories" (future repositories are included automatically) or the user adds it in the installation settings. Organization owners can block or limit the app; Fyleon cannot bypass that.

## 5. Dangerous operations (enforced in `github_danger.dart`, used by `GitHubApi`, so no screen / Forge step can skip it)
- **Blocked in code** (never sent): delete repository, transfer repository, delete organization, delete/revoke apps or tokens. (GitHub gives the same Administration permission for create and delete, so the block is done by Fyleon, not by GitHub.)
- **Typed confirmation required** (user types `owner/repo`): delete branch/tag/release/file/run/comment, rename repo, change visibility, archive, change default branch, merge pull request, add/remove collaborator, move a ref.
- Everything else is allowed, and write screens still show a preview first.

## 6. Capability map (what is planned; "supported" only after it works on a real account)
| Area | Planned in | Notes |
|---|---|---|
| Connect / disconnect / installations / permissions view | CS6-A (written) | needs compile + real-account test (CS6-B) |
| Repositories: list, search, details, read/create/edit files, branches, tags, create (personal + org), rename, description, visibility, collaborators (read), download | CS7 | personal and organization creation verified separately |
| Git-like operations via REST: commit, compare, history, diff, branches, tags, backup upload/restore, conflict detection | CS7 | Git Data API; no local libgit2 |
| GitHub Actions: workflows, runs, jobs, logs, dispatch with inputs, cancel, re-run, artifacts, enable/disable, edit workflow files | CS8 | |
| Pull requests: list, create, diff, review, comments, request review, merge, close, checks | CS9 | |
| Issues: list, create, edit, comment, close/reopen, labels, milestones | CS9 | Discussions/Projects v2: not now (GraphQL, extra permissions) |
| Releases: list, create, upload/download assets, tags | CS10 | |
| Checks/statuses/deployments/environments (read) | CS10 | |
| Packages publish, webhooks, security alerts | not planned now | need extra permissions; GitHub App tokens are not accepted by every package registry |
Order change: Forge = CS11, Fyleon Actions = CS12, terminal = CS13, desktop = CS14, dev toolkit = CS15, hardening = CS16.

## 7. Old OAuth presets audit (nothing useful lost)
| Old preset | Now |
|---|---|
| Only who I am (`read:user`) | `GET /user` works with any GitHub App user token |
| Public repositories (`public_repo`) | user picks repositories at install; app asks only what the install allows |
| Public + private (`repo`) | "All repositories" install, or selected ones |
| Repos + workflow files (`repo workflow`) | Workflows: write permission is part of the app registration |
| Disconnect + revoke guide | kept; screen links to the installation page |
| Redaction, host allow-list, secure store, 401 handling | kept; 401 handling now renews instead of logging out |

## 8. Registration - exact values (GitHub > Settings > Developer settings > GitHub Apps > New GitHub App)
1. **GitHub App name**: `Fyleon`. If GitHub says it is taken use `Fyleon Code Studio` (slug `fyleon-code-studio`) and tell me the final slug. (Availability of the slug `fyleon` could not be checked from here.)
2. **Description**: `Fyleon Code Studio: browse, back up and manage your own GitHub repositories, workflows, pull requests and issues from the Fyleon app.`
3. **Homepage URL**: `https://dd-tech-labs-hub.vercel.app/products/Fyleon/index.html`
4. **Identifying and authorizing users**: Callback URL: **leave empty**. (If GitHub refuses an empty field, stop and tell me; do not type the Homepage URL.)
   - [x] **Expire user authorization tokens** (checked; this gives the 8 h token + refresh token)
   - [ ] Request user authorization (OAuth) during installation: **unchecked**
   - [x] **Enable Device Flow**: **checked**
5. **Post installation**: Setup URL empty; "Redirect on update" unchecked.
6. **Webhook**: **Active unchecked** (no webhook URL, no webhook secret).
7. **Repository permissions** (everything else "No access"): Actions **Read and write**; Administration **Read and write**; Checks **Read-only**; Commit statuses **Read-only**; Contents **Read and write**; Deployments **Read-only**; Environments **Read-only**; Issues **Read and write**; Metadata **Read-only** (automatic); Pull requests **Read and write**; Workflows **Read and write**.
8. **Account permissions / Organization permissions**: none. **Subscribe to events**: none.
9. **Where can this GitHub App be installed?** `Any account`.
10. Click **Create GitHub App**. Then:
    - Copy the **Client ID** (starts with `Iv`). It is public. Put it in `config/github.json` -> `clientId`. Put the slug (from `https://github.com/apps/<slug>`) in `appSlug`.
    - Do **NOT** click "Generate a new client secret". Do **NOT** click "Generate a private key". Fyleon needs neither, and a secret or key must never be in the app.
    - Optional: upload a logo.
11. Install it on your own account: `https://github.com/apps/<slug>/installations/new` and choose **All repositories** or **Only select repositories**. Changing it later: github.com > Settings > Applications > Installed GitHub Apps > Configure.
Owner note: the Fyleon Privacy Policy / Data Safety pages say "no account, no cloud". Code Studio's optional GitHub connection should be described there before this ships.

## 8b. Permission note after the first real login (session 47)
The owner's real installation screen listed: checks, issues, actions, contents, metadata, statuses, workflows, deployments, environments, pull_requests, administration and **repository_creation**. So the install worked, repository access was "only selected repositories", and GitHub shows a `repository_creation` permission that was not in the registration list above. Least-privilege option for the future: if rename/visibility are not needed, Administration could be dropped and only Repository creation kept (a permission change makes every user approve an update, so it is a conscious later decision).
Also new (changelog 2026-10-13): `installation_repositories: write` lets an app add/remove repositories in an installation (organization-level API). Not requested now. Until then, with "Selected repositories", a repository created in Fyleon is visible at once only if GitHub grants the creator app access (official text); if not, Fyleon tells the user to add it in the installation settings (link shown).

## 9. Implementation checklist
| Item | State |
|---|---|
| Device flow for GitHub App (no scope, TokenGrant with expiry) | written, not compiled |
| Atomic credential record + legacy token migration | written, not compiled |
| Single-flight refresh + rotation + in-memory recovery | written, not compiled |
| `GitHubApi` (silent refresh, 401 retry, no blind write retry, redaction, permission hint) | written, not compiled |
| Danger guard (blocked / typed confirmation) | written, not compiled |
| Connect screen: installations, repository access, permissions in plain words, manage links | written, not compiled |
| Tests `test/session44_test.dart` (41 cases: mocked GitHub + repository hygiene) | written, **not run** |
| CS6-B: compile, run tests, register the App, real login, real refresh after 8 h, personal + org repo creation | **todo (needs owner + device)** |
| CS7 repositories: list, create (personal + org), browse, read/write file, branches, history, one-commit upload with preview, download (written, mocked tests `test/session47_test.dart`, not run) | written, not compiled |
| CS7 real-account checks: personal create, org create, commit, upload, conflict | **todo (owner + device)** |
| CS8 GitHub Actions: workflows, run with inputs (parsed from the workflow file), runs, jobs/steps, logs, failure summary, cancel, re-run, artifacts, enable/disable, edit workflow file (written, mocked tests `test/session48_test.dart`, not run) | written, not compiled |
| CS8 real-account checks: dispatch android.yml, watch a run, read a log, download an artifact | **todo (owner + device)** |
| CS9 pull requests + issues: lists, create (PR compares branches first), details, comments, labels, close/reopen, edit, PR files with coloured diff, checks summary, reviews, request review, merge with typed confirmation + head-sha guard (written, mocked tests `test/session49_test.dart`, not run) | written, not compiled |
| CS9 real-account checks: create issue, comment, create PR from a test branch, review, merge | **todo (owner + device)** |
| CS10 releases (list, create with tag check, upload/download assets via uploads.github.com, tags) + read-only checks, deployments, environments (written, mocked tests `test/session51_test.dart`, not run) | written, not compiled |
| CS10 real-account checks: create a draft release, upload an APK, download it | **todo (owner + device)** |
Completion rule: CS6 is complete only after CS6-B passes.
