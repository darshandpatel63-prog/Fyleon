# SECURITY_SECRETS_SETUP.md - credentials of Fyleon (audit of session 46)

Rule: no secret is ever typed into source code, JSON/YAML files, docs or chat. Secrets live only in **GitHub Actions secrets** (for the build) or in the **phone's secure storage** (for the user's own login). An installed app can NOT read GitHub repository secrets, so none is needed at runtime.

## 1. Credential inventory (checked against the real workflows and code)
| Name | Purpose | Public / Secret | Needed by | Stored in | How obtained | When | Rotation |
|---|---|---|---|---|---|---|---|
| `ANDROID_KEYSTORE_BASE64` | upload keystore (release signing) | **Secret** | `android.yml` (release variant) | GitHub repository secret | read by `${{ secrets.ANDROID_KEYSTORE_BASE64 }}`, written to a temp file in the runner | build | only if the key is lost / compromised |
| `ANDROID_KEYSTORE_PASSWORD` | keystore password | **Secret** | `android.yml` | repository secret | `${{ secrets.* }}` | build | with the keystore |
| `ANDROID_KEY_ALIAS` | key alias | Secret (kept with the others) | `android.yml` | repository secret | `${{ secrets.* }}` | build | with the keystore |
| `ANDROID_KEY_PASSWORD` | key password | **Secret** | `android.yml` | repository secret | `${{ secrets.* }}` | build | with the keystore |
| `PUSH_TOKEN` | lets workflows push changes to `.github/workflows/` and keep the version box in `android.yml` up to date | **Secret** (fine-grained PAT) | `import-zip.yml`, `android.yml` ("Save the version for the next run") | repository secret | you create it (section 3) | build | PAT expiry date you chose; renew before it ends |
| GitHub App **Client ID** | tells GitHub which app is logging in (Device Flow) | **Public** | the app, at runtime | `config/github.json` -> `clientId` | GitHub App settings page | runtime | never |
| GitHub App **slug** | builds the "Install Fyleon" link | **Public** | the app | `config/github.json` -> `appSlug` | last part of `github.com/apps/<slug>` | runtime | never |
| User's GitHub access token + refresh token | the user's own login | **Secret (per user)** | the app | Android Keystore via flutter_secure_storage, one record `github_credentials_v2` | Device Flow on the phone | runtime | automatic (8 h / 6 months), see GITHUB_APP_ARCHITECTURE.md |
| AdMob app / unit ids | ads | Public (shipped in every app) | `config/fyleon_config.json` | config file | AdMob console | build / runtime | never |
| Format Pack **public** key | verifies downloaded packs | Public | app | `config/packs.json` -> `publicKey` | `packs-key.yml` | runtime | with key change |

Credentials Fyleon deliberately does **not** have: GitHub App **client secret**, GitHub App **private key**, webhook secret, any backend variable (there is no backend). Do not generate them.
Not found in the repo (so no secret name is invented): a Format Packs signing **private** key and its workflow `packs-key.yml` are mentioned in `config/packs.json` but the workflow file is not in this repo. Format Packs signing is therefore not set up yet (`publicKey` is empty).

## 2. Secrets table
| Secret / Variable Name | Purpose | Type | Storage Location | GitHub Environment | Required |
|---|---|---|---|---|---|
| `ANDROID_KEYSTORE_BASE64` | release signing keystore | Secret | Settings > Secrets and variables > Actions > **Repository secrets** of the Fyleon repository | none | **Yes for release builds**; debug builds do not need it |
| `ANDROID_KEYSTORE_PASSWORD` | keystore password | Secret | Repository secrets | none | Yes for release |
| `ANDROID_KEY_ALIAS` | key alias | Secret | Repository secrets | none | Yes for release |
| `ANDROID_KEY_PASSWORD` | key password | Secret | Repository secrets | none | Yes for release |
| `PUSH_TOKEN` | push workflow files, remember the build version | Secret | Repository secrets | none | Optional (without it: workflow files in a ZIP import are skipped, the version box keeps an old default) |
No GitHub **Environments** are used. They are not needed now; add `production` only if you later want an approval step before releases.
No GitHub **Variables** are needed (public values live in `config/*.json`).

## 3. How to create each secret (repository: your Fyleon repository)
Open the repository > **Settings** > **Secrets and variables** > **Actions** > **New repository secret**. Name = exact name from the table.
- `ANDROID_KEYSTORE_BASE64`: on your own computer run `base64 -w0 upload.jks` (Linux/macOS; on Windows PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes("upload.jks"))`) and paste the output as the value. The keystore file itself is never committed. Keep a private backup of the keystore: if it is lost an update to the same Play listing is impossible.
- `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`: the values you chose when the keystore was created.
- `PUSH_TOKEN`: github.com > profile > Settings > Developer settings > Personal access tokens > **Fine-grained tokens** > Generate new token. Repository access: **Only select repositories** > the Fyleon repository. Permissions: **Contents: Read and write**, **Workflows: Read and write**. Set an expiry (for example 90 days) and note it. Paste as the secret.
Never paste any of these values in a chat or an issue.

## 4. Which code reads what (automatic usage)
| Credential | Read by |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | `.github/workflows/android.yml` step "Prepare signing key" (fails with a clear message naming the missing secrets) |
| `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` | `android.yml` step "Collect outputs" (signing / verification) |
| `PUSH_TOKEN` | `import-zip.yml` (checkout token for workflow files), `android.yml` step "Save the version for the next run" |
| Client ID + slug | `lib/features/codestudio/github/github_auth.dart` (`loadGitHubConfig`) from `config/github.json` |
| User's tokens | only `CredentialVault` (`github_credentials.dart`) through `SecretStore` (`core/security/secret_store.dart`) |
GitHub masks secret values in workflow logs automatically; the workflows never `echo` a secret. Workflow permissions are limited (`contents: write` where a push is needed, `contents: read` for the smoke test).

## 5. Protections in the code
- `.gitignore` blocks keystores (`*.jks`, `*.keystore`), `.env*`, `*.pem`, `*.p12`, `*.key`, `secrets/`, `key.properties`, token files.
- `redactSecrets()` strips GitHub token patterns (`ghp_`, `gho_`, `ghu_`, `ghs_`, `ghr_`, `github_pat_`) and given values from every user-visible error; `GitHubApi` redacts messages with the active token.
- HTTP layer only talks to `https://github.com` and `https://api.github.com`.
- Tokens are never written to SharedPreferences, files, logs, ZIP exports or backups (the project backup code of CS7 must exclude `.env*`, key files and `.fyleon/forge/config/secrets*`; a test for that comes with CS7).
- Tests: `test/session44_test.dart` checks (mocked GitHub): credentials only in the secure store as one record, prefs hold only the login name, old refresh token removed after rotation, no `client_secret` sent, errors never contain tokens, only GitHub hosts allowed.

## 6. Missing configuration (what only you can do)
1. Register the GitHub App (docs/GITHUB_APP_ARCHITECTURE.md section 8) and put the **Client ID** and **slug** into `config/github.json`.
2. For release builds: the four `ANDROID_*` secrets (if not already there).
3. Optional: `PUSH_TOKEN`.
4. Real AdMob ids in `config/fyleon_config.json` before a release build (the workflow checks this).
5. Format Packs signing (workflow + key) is not set up.
6. Update the website Privacy Policy / Data Safety text to describe the optional GitHub connection.
