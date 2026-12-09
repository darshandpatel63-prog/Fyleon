# MONETIZATION

## AdMob (Phase 1)
| Format | Where | Rules |
|---|---|---|
| Banner | bottom of the main screen, above navigation | loads silently; hidden until loaded; never in viewers |
| Interstitial | after the user CLOSES a file | every 4th close, min 180 s gap (remote-configurable) |
| Rewarded | unlock a premium theme for 24 h | only when the user taps "Watch ad" |
| Native (small template) | after every 4 items in lists/grids, Files home, Settings | max 6 per list, hidden until loaded, labelled "Ad" by AdMob |
| Banner + native (Dash, Apps) | bottom banner on Dash home/send/receive/transfer and on the Apps screen; native ad after every 3 files on Dash lists (remote `ads.dashNativeEvery`), after every N items on the Apps list | never blocks sending/receiving; hidden until loaded; no interstitial inside Dash |
The video player screen shows NO ads WHILE watching (no banner, no native). Since session 16 (owner request, "like MX Player"):
one **interstitial when the user leaves the player**, only if the video played at least 30 s, on every 2nd such exit, at least 180 s after the last
full-screen ad, never in the background / pop-up window. Remote keys under `ads`: `videoInterstitial`, `videoInterstitialEvery`,
`videoInterstitialMinWatch`, `videoInterstitialMinGap` (min 60 s). The same exit is not counted again by the file-close interstitial.
The video library list keeps the normal bottom banner + native ads.
Session 18 (new format viewers): the list / table / info viewers (Inspector, CSV, JSON/XML tree, contacts, calendar, mail, fonts, subtitles,
certificates, notebooks, ODF/RTF/FB2 text, GPS) show ONE small banner under the content (never over it, never a pop-up), remote switch
`ads.viewerBanner` (default true). Full-screen readers (comics, decoded pictures, 3D, PDF, EPUB, video) get NO banner.
Closing any of these viewers counts for the normal file-close interstitial (every 4th close, min 180 s gap) exactly like the old viewers.
Rewarded interstitial and app open: the ids are already in `config/fyleon_config.json` (and the test ids in `AppConfig`), but the app does not show these two formats yet (later, carefully capped).

## GPS Camera ads (session 20)
- Ads appear ONLY in the GPS Camera (camera + review screens). One persistent **banner** strip at the very bottom, outside the camera picture (it can never be in a photo). Remote switch `ads.gpsBanner`.
- ONE shared **interstitial** rule (`GpsAdPolicy`): due after 3 openings OR 3 saved photos (`ads.gpsInterstitialEvery`), shown only at a safe moment (after the review / last-photo screen is closed), at least 10 minutes apart
  (`ads.gpsInterstitialCooldown`, minimum 120 s), never on launch, never while framing, taking, saving or editing. Switch: `ads.gpsInterstitial`. Opening from the home-screen widget counts as an opening.
- **Rewarded** (separate, voluntary): "Remove Fyleon logo" in the stamp editor = 1 hour, only when the SDK confirms the reward; the expiry is saved and capped at 1 hour.
- Nothing network-related (ads, remote settings) starts before the user agreed to the terms on the first start.
- Weather (`gps.weather`) uses Open-Meteo: its free plan is for NON-commercial use. Keep it OFF in the monetised app until you have a commercial plan or another provider. Map tiles: OpenStreetMap standard tiles, light use only; heavy use needs a paid tile provider (`gps.tileUrl`).

## Which ads does a build show? (decided by the BUILD, not by editing files)
Run: GitHub > Actions > "Android Build" > Run workflow > choose **release** or **debug**.
| Choice | Ads | Files | Signed with |
|---|---|---|---|
| **release** | **REAL** ad units from `config/fyleon_config.json`, real AdMob app id in the manifest | APK (Amazon Appstore / sideload) + AAB (Google Play) | your upload key (GitHub secrets) |
| **debug** | Google **TEST** ads only, Google's sample app id | one APK (quicker, no AAB) | debug key, not for any store |
Settings > About shows `TEST ads` or `LIVE ads`, so you can always check which app you are holding.
The workflow refuses to build a release when a real id is missing in the config (or is a Google test id) or when the signing secrets are missing.
`useTestAds` in the config file only matters for builds NOT made by the workflow (`flutter run` on a computer).

## Safety rules (account protection)
- Test ids are in code (`AppConfig`). Real ids go ONLY in `config/fyleon_config.json` (ad unit ids are not secrets; keystore + passwords stay in GitHub secrets).
- Never click your own LIVE ads (can get the AdMob account banned). Test with the debug build (test ads).
- Ads must never delay opening a file or cover content.
- EU/UK/CH: UMP consent is implemented; create the consent message in the AdMob console (Privacy & messaging).
- Add a privacy policy URL in the store console and in AdMob.

## AdMob setup of this app
- Package name: **`com.fyleon.app`** (use exactly this in AdMob > Apps > App settings and in every store).
- Store listing for AdMob: Amazon Appstore link once the app is approved (add it in AdMob > App settings; then AdMob can verify the app).
- Ad units created: banner, interstitial, rewarded, native, rewarded interstitial, app open (ids are in the config file).
- Fire tablets / devices WITHOUT Google Play services do not show AdMob ads at all (Google Mobile Ads needs Play services). Phones that install from the Amazon Appstore but have Play services are fine.

## Later: subscription (Fyleon Pro)
- Must use Google Play Billing / Apple In-App Purchase. Account login alone cannot take payment.
- Prices live in the store consoles; show them from the store API. Entitlements/flags via Remote Config.
- Pro = no ads, all themes, advanced tools. Account (Google sign-in) is only needed for restore/sync, not for payment.
- Premium themes on platforms without ads (desktop) are currently open; revisit with the subscription.


## Gallery ad placement (session 24)
- Banner: bottom of the Gallery screen.
- Native: between blocks of pictures in the timeline (one after about `nativeEveryNItems x 2` rows) and in the Albums / Places grids, at most `nativeMaxPerList`; invisible until loaded, never over a picture.
- Interstitial: only after the picture viewer or the collage screen is closed (`onFileClosed`: every `interstitialEveryNFileCloses` closes, minimum `interstitialMinGapSeconds`). Never before opening a picture, never during editing, markup, slideshow or batch work.
- All three follow the remote switches (`bannerEnabled`, `nativeEnabled`, `interstitialEnabled`).


## Music and Voice Recorder ad placement (session 25)
- Banner: bottom of the Music library, Music player and Voice Recorder (not while recording). Remote switch `ads.musicBanner`.
- Native (small): between songs in the library list, same rule as other lists (`nativeEvery`, `nativeMax`), switch `ads.musicListNative`.
- Native (large, medium template, picture OR video, video starts muted, never takes audio focus): on the player screen in the scrolling middle part only. `ads.musicNativeSlots` = 0-2 (default 1); short screens show fewer; the cover tile in the centre never shows an ad yet (M8).
- Interstitial: NOT on the music player and NOT on the recorder (music may keep playing; recording must never be interrupted). Post-export interstitial comes with the audio editor (see MUSIC_PLAN.md M4 / M8) and only after the file is saved.
- Every slot is invisible until loaded; no internet / no fill / no consent = nothing is drawn.

- Audio editor (session 28): no ad while saving; the result screen shows one large native ad + the banner; no interstitial yet (planned with M8, after the file is saved, with cooldown).

- Session 31: Merge result screen = one large native ad + banner (same rule as the editor); no ad while saving; Playlists, Lyrics and the Tools menu have no extra ad slots.

- Session 33: post-export interstitial: editor + merge result screens, only when the owner leaves a result screen (Close), every 2nd saved result, 10 minute cooldown (`ads.editorInterstitial`, `ads.editorInterstitialEvery`, `ads.editorInterstitialCooldown`); never while saving or before the file exists.

- Session 36: optional large native ad in the CENTRE tile of the music player (`ads.musicCenterNative`, OFF by default): it replaces the cover only while an ad is loaded, sits in the scrolling middle part, never near the controls, and counts as one of the at most two large native ads on that screen.
