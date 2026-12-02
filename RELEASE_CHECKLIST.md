# RELEASE CHECKLIST

## A. First CI build
- [ ] Repo created, ZIP content uploaded (incl. `.github/workflows/android.yml`)
- [ ] Actions > Android Build > Run workflow (draft release ON)
- [ ] Green build; download APK; install; test every viewer; note bugs in HANDOVER.md

## B. Create the upload keystore (once, on a computer or Termux)
    keytool -genkeypair -v -keystore upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias fyleon
Back it up safely (password manager + offline copy). Losing it = painful (Play App Signing can reset upload keys, but plan ahead).
Then add GitHub Secrets (Settings > Secrets and variables > Actions):
- `ANDROID_KEYSTORE_BASE64`  = output of `base64 -w0 upload.jks`
- `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` (fyleon), `ANDROID_KEY_PASSWORD`
Never commit the keystore. Never paste it in chat.

## B2. R8 / code shrinking
Currently OFF (`build.shrinkCode=false` in config) because R8 broke WorkManager at startup. Before the store release:
set it to true, run "Android Smoke Test"; if the app starts, keep it (smaller, obfuscated app). If not, leave it off.

## B3. Amazon Appstore (first target)
- Build: Actions > Android Build > Run workflow > **release** > take `Fyleon-<version>-b<N>-release.apk` from the draft release (Amazon takes APK; check Amazon's current rules if you want to send the AAB instead).
- Package name `com.fyleon.app`. Each upload needs a higher build number: the workflow uses the run number, so it always grows.
- Test first with the **debug** build on a phone (test ads), then release.
- After approval: add the Amazon store link to the app in AdMob (App settings), so AdMob can verify it.

## C. Before Play Store
- [x] Real AdMob ids are in `config/fyleon_config.json` (session 9). The **release** build shows them automatically; the debug build shows test ads
- [ ] Package name for the stores and AdMob: `com.fyleon.app`
- [ ] AdMob consent message (GDPR) created; app-ads.txt if you have a website
- [ ] Privacy policy URL; Data safety form (ads, no data collected by Fyleon itself); content rating
- [ ] App name/trademark check; store listing text, icon 512, feature graphic 1024x500, screenshots
- [ ] Decide `allFilesAccess`: if true, submit the "All files access" declaration with a video; else keep picker-only
- [ ] Target API level meets Play's current requirement (the Flutter 3.47 template should; verify in Play Console)
- [ ] Internal testing track first, then closed/open testing, then production (new personal accounts need a closed test period)

## C2. Play Console declarations for this app
- All files access (MANAGE_EXTERNAL_STORAGE): core feature = file manager. Prepare a short video and justification.
- Intent filters for VIEW/SEND with any MIME type are allowed for file managers/viewers.
- If an installed-apps list is added later: QUERY_ALL_PACKAGES needs its own declaration (or use a narrower approach).
- REQUEST_INSTALL_PACKAGES (install APK from the file manager): declaration + short video.
- PACKAGE_USAGE_STATS ("Usage access") is a special permission the user turns on; explain in the listing that it is used only for app sizes.
- FOREGROUND_SERVICE_MEDIA_PLAYBACK: declare "media playback" use (background audio/video sound).
- Camera (QR scanner) and local network use (Dash) belong in the privacy policy / Data safety text (nothing is uploaded).
- QUERY_ALL_PACKAGES stays OFF unless the owner wants the full system-app list (file managers may declare it).
- GPS Camera (session 20): CAMERA + ACCESS_FINE/COARSE_LOCATION (foreground only, no background location). Data safety: location is used on the device (approximate + precise) and sent only as map tile numbers / optional weather coordinates; say so, and check the website privacy / data-safety / permissions pages mention the GPS Camera.
- Weather: keep `gps.weather` OFF until Open-Meteo's commercial plan (or another provider) is in place. Map tiles: OpenStreetMap standard tiles are for light use; plan a paid provider before many users.
- First-start agreement links (terms, privacy, disclaimer) must stay online at the addresses in `lib/features/legal/legal_links.dart`.
- Data safety: no data leaves the device except AdMob (ads) and optional Google Drive backup (later).

## D. Each release
- [ ] Bump `version:` in pubspec.yaml (name part); build number = CI run number
- [ ] Update HANDOVER.md, FEATURES.md
- [ ] Run workflow with draft release; test the signed APK; upload the signed AAB to Play; publish the GitHub draft release when ready

## E. Other platforms (later)
iOS/macOS: Apple Developer account, macOS runner, signing certs/profiles. Windows: MSIX or installer on `windows-latest`. Linux: AppImage/deb/snap.


## Session 25 additions (Music, Voice Recorder, widgets)
- [ ] Play Console: declare `RECORD_AUDIO` (voice recorder, user-initiated, foreground only in v1). Data safety: audio recordings stay on the device and are not collected or shared; check the website privacy / permissions pages mention the microphone.
- [ ] When the recorder service arrives (M5b): declare the microphone foreground-service type and the use case in the Play Console.
- [ ] Store listing screenshots: Music library, Music player, Voice Recorder, Home widgets screen, the four widgets on a home screen.
- [ ] Check on a real phone: widgets show the Fyleon logo on dark and light wallpapers; tap opens the feature when Fyleon is closed; GPS Camera widget still works.

## Session 30 additions
- [ ] Play Console > App content > Foreground service permissions: declare `FOREGROUND_SERVICE_MICROPHONE` (voice recorder; the user starts it, a notification is shown, user can stop it). Add a short demo video if asked.
- [ ] Test the recording notification on Android 13, 14 and 15 phones (notification permission denied and granted).
