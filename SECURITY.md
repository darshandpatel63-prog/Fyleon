# SECURITY

## Rules
- No API keys, keystores, passwords or tokens in the repo. `.gitignore` blocks `*.jks`, `*.keystore`, `.env`, `key.properties`.
- Signing keys live only in GitHub Secrets (and the owner's safe backup). Never paste them in chat.
- AdMob ids are not secrets but still come only from `config/fyleon_config.json`.
- Files never leave the device. Fyleon has no server and no cloud storage.
- Remote config is data only (numbers/flags); no remote code.
- Parsing of untrusted files (EPUB/Office/ZIP) runs in isolates; size limits protect memory (see AppConstants).
- ZIP listing never extracts files (no zip-slip risk yet). When extraction is added: sanitize paths, limit size/ratio.

## Open with / Share (incoming files)
Fyleon registers for VIEW/SEND/SEND_MULTIPLE of any type. Incoming content:// files are copied into the app cache
(`cache/incoming/<time>/`) and opened read-only from there. Names are sanitized. Nothing is uploaded.

## Installing APKs
Fyleon never installs silently: it hands the APK to Android's own installer (FileProvider read-only URI). The user must allow
"install unknown apps" for Fyleon. Play Protect checks the app as usual. The SHA-256 of the file is shown so it can be compared.
Play Console: REQUEST_INSTALL_PACKAGES needs a declaration (file manager use case).

## Safe folder
PIN is stored only as a salted SHA-256 hash (prefs). Files sit in the app-private directory (other apps cannot read it
without root). Not yet encrypted at rest; 5 wrong PINs close the screen; "Forgot PIN" erases the folder. Plan: AES-GCM
with a key in Android Keystore + biometric unlock.

## Trash
Deleted items move to a hidden folder `.FyleonTrash` on the same storage (with a .nomedia file). Anyone with file access
can still read them there until they are purged (30 days) or deleted forever.

## Fyleon Dash (file sharing, session 8)
- Works only while the Send / Receive screen is open; the TCP server and the UDP beacon stop when it closes (running transfers are cut).
- Entering via QR or the 5-7 digit code = automatic accept; picking from the nearby list needs the sender's tap on Accept (90 s timeout).
  5 wrong codes from one address block it for 60 s. The code is random (Random.secure), new for every sending session.
- File names from the other device are never trusted (no folders, no leading dots, no special characters; never overwrites: "name (1).ext").
- Plain TCP sockets: **data is NOT encrypted yet** and the beacon is visible to everybody on the same network. Use own Wi-Fi / hotspot.
  Plan: ChaCha20-Poly1305 with a key carried in the QR code (and a PAKE for the typed code).
- The beacon contains device name, number/size of files and a short hash of the code (only a hash prefix; a 6-digit code can still be
  brute-forced offline from it, so the sender's approval/rate limit is the real protection, not the hash).
- Unknown files are written to `Download/Fyleon` (never executed). Tapping a received APK goes through the normal Android installer.

## Apps screen (session 8)
- Reads the list of installed apps through a launcher `<queries>` intent (no QUERY_ALL_PACKAGES by default).
- PACKAGE_USAGE_STATS is not granted by a dialog: the user switches "Usage access" on in Android settings; it gives sizes, cache and last-used only.
- Fyleon cannot and does not clear other apps' data silently; every cache clean-up goes through Android's own pages / dialog.

## Local preview server
`features/preview/local_server.dart` binds to 127.0.0.1 only (not reachable from the network), serves only files inside the
project folder (path traversal blocked), random port, stopped when the preview closes. Android allows plain HTTP for
127.0.0.1/localhost only (network_security_config.xml, written by tool/patch_android.py). Preview pages run JavaScript:
only open projects you trust.

## All files access
Optional runtime permission (Settings > Special app access). The manifest permission is controlled by
`features.allFilesAccess` in config/fyleon_config.json. Play Store needs the "All files access" declaration; if it is
rejected, set the flag to false and Fyleon falls back to the file picker.

## Permissions (Android)
INTERNET, ACCESS_NETWORK_STATE, AD_ID (ads). Session 8: ACCESS_WIFI_STATE + CHANGE_WIFI_MULTICAST_STATE (Dash discovery), WAKE_LOCK + FOREGROUND_SERVICE + FOREGROUND_SERVICE_MEDIA_PLAYBACK + POST_NOTIFICATIONS (background audio), REQUEST_DELETE_PACKAGES (uninstall), PACKAGE_USAGE_STATS (app sizes), CAMERA via the QR scanner plugin (camera hardware not required). Optional: QUERY_ALL_PACKAGES (`features.queryAllPackages`). Optional (only if `allFilesAccess=true`): MANAGE_EXTERNAL_STORAGE,
READ_EXTERNAL_STORAGE (<= Android 12). Play restricts all-files access; a declaration form is required.

## Supply chain
- Flutter pinned to 3.47.x; `pubspec.lock` is committed by CI after the first run (review dependency updates).
- Actions used: checkout, setup-java, flutter-action, upload-artifact, softprops/action-gh-release. Pin to commit SHAs before production.
- Run `flutter pub outdated` and review release notes before upgrading plugins.

## Residual risks (honest)
- No app is "unhackable". Malicious files could exploit bugs in PDF/image libraries; keep plugins updated.
- Rewarded-theme unlock is stored locally (prefs) and can be tampered with on rooted devices. Acceptable for cosmetics.
- AI Vault (later) must use Keystore/Keychain + biometric gating; see AI_VAULT_SPEC.md.

## Format Packs (session 19)
- Packs are DATA (kind D) or sandboxed modules (kind W, not active yet). Native code (kind N: .so/.dex/.jar/.apk) is never downloaded:
  refused by `tool/build_packs.py` and by the app (`validatePackFiles`).
- The pack list (`packs_index.json`) is signed with Ed25519. The PRIVATE key exists only as the GitHub secret `PACKS_SIGNING_KEY`
  (made by the "Packs key" workflow, passed to `gh secret set` through stdin, never printed). The PUBLIC key is in `config/packs.json`.
- Every download: HTTPS + signature of the list + SHA-256 of the zip + allowed file types + no paths outside the pack folder.
  A pack that fails any check is deleted and never used. Packs live in app-private storage and never touch the user's files.
- Remote config cannot add a pack, change a download address or enable code; the list can only switch a pack OFF (`"disabled": true`).

## GPS Camera, permissions and agreement (session 20)
- Camera and location are asked only when the GPS Camera opens (camera first, then location, one question at a time). Location is used only while the camera screen is open; camera, GPS and sensors stop when the app leaves the screen. The widget runs nothing in the background.
- Photos and location stay on the phone. Network use of the GPS Camera: map tiles (the coordinates of the photo spot, as tile numbers), and optional weather (coordinates, off by default). The address comes from the phone's own geocoder.
- Saved photos get a copy written by Android MediaStore (Pictures/Fyleon GPS Camera). Hidden EXIF GPS is written only when the switch is on and only into the gallery copy. Sharing from Fyleon sends the stamped picture without hidden location data.
- Remote tile address (`gps.tileUrl`) must be https, otherwise it is ignored.
- Legal pages open in the phone's browser (`openUrl` accepts only http/https). The agreement (version + time) is stored in SharedPreferences on the phone; nothing is sent.
- Permissions page: Fyleon never grants itself a permission. Switching on shows the Android question or the Android page; switching off uses Android 13+ `revokeSelfPermissionOnKill` or the Android settings page.


## Voice Recorder and Music (session 25)
- The microphone permission is asked only when the user taps Start recording. Recording is always visible: the screen shows it, Android shows its own microphone indicator, and Fyleon never hides or disguises it. There is no secret or background recording mode; v1 pauses when the app is left. A later foreground service will show an ongoing notification with Pause / Resume / Stop.
- Recordings are never uploaded; they stay on the phone in Recordings/Fyleon (or the app folder). The microphone is optional hardware (`required=false`).
- A recording is written to a hidden working file and renamed when stopped; a discarded or empty recording is deleted.
- Music tags and cover pictures are read on the phone (MediaMetadataRetriever); play history is stored only in SharedPreferences on the phone.
- Home-screen widgets are exported receivers that only show a picture and send a fixed action to Fyleon (`OPEN_VIDEO`, `OPEN_GALLERY`, `OPEN_MUSIC`, `OPEN_RECORDER`, `OPEN_GPS_CAMERA`); they carry no data and `fyleonRouteForAction` ignores every other action.

- Audio editor (session 28): works only on files the owner opened, never changes the original, writes `<name>.part` then renames, deletes the half file on cancel / error. Nothing leaves the phone.

- Recording service (session 30): the microphone foreground service always shows an ongoing notification while it records (title, timer, Pause / Resume / Stop); there is no hidden recording. It is stopped when the recording ends or the app is swiped away. Interrupted recordings stay on the phone only and are shown to the owner to recover or delete.

- Voice clean-up (session 33) runs fully on the phone (no network, no cloud AI); previews are written to the cache folder `fyleon_preview` and deleted at the next preview.

- Background music mix (session 35): the chosen music file is only read; its decoded copy lives next to the output as `<name>.bed` and is deleted when the save ends, is cancelled or fails.


## Code Studio: GitHub connection and secret store (rewritten in session 46)
Full design: docs/GITHUB_APP_ARCHITECTURE.md. Credential inventory and setup: docs/SECURITY_SECRETS_SETUP.md.
- GitHub **App** + **Device Flow**. No password, no client secret, no private key, no backend and no callback URL exist in or behind the app. Only the public Client ID and slug are in `config/github.json`.
- The login (access token + refresh token + expiry times) is ONE record in Android Keystore (`github_credentials_v2`, flutter_secure_storage). Never in SharedPreferences (only the login name), files, logs, ZIPs, backups or error texts (`redactSecrets()`).
- Silent renewal: refresh 5 minutes before expiry, single-flight, rotation in one write, in-memory recovery if the write fails. "Connect again" only when GitHub really rejects the refresh token or it expired.
- Network: only `https://github.com` and `https://api.github.com`, only after a user action or a feature that needs GitHub. No background service.
- Writes are never retried blindly (timeout / 5xx -> `OutcomeUnknown`); 401 is retried once after a refresh.
- Dangerous operations are enforced in the service layer: repository delete / transfer / org delete are blocked; branch, tag, release, file, merge, rename, visibility and collaborator changes need a typed confirmation.
- Disconnect deletes the login from the device. Uninstalling the app on GitHub: github.com > Settings > Applications.
- Limits: not compiled or tested against a real account yet (CS6-B). GitHub gives the same Administration permission for create and delete, so deletion safety is Fyleon's own rule, not GitHub's.
