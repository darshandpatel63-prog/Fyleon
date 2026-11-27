# VIDEO PLAYER v3: plan (MX-Player-level tools, pop-up window, exit ads, battery)

Package `com.fyleon.app` | Written 27 Nov 2026 (session 16) | Status words: `planned` -> `code written` -> `CI passed` -> `device tested` -> `known limitation`.
v1 = own player UI (session 11), v2 = quality engine Media3 + sound & picture (session 15, see `VIDEO_V2_PLAN.md`). v3 builds on both; nothing of v1/v2 is removed.
Everything marked **code written** was written in session 16 and NOT compiled or run yet (no Flutter SDK where the code is written; CI compiles it).

---

## 1. What the owner asked for (two screen recordings, 27 Nov 2026)

1. **Bug** (`1000139938_1.mp4`, Fyleon): after a video ended, the "Play again" button stayed in the middle. Dragging the video back did NOT remove it;
   it only went away when tapped. While playing again, the pause button and the replay button were both on screen, on top of each other.
2. **Interstitial ads like MX Player** (`1000139940_1.mp4`, MX Player).
3. **Pop-up window like MX Player**: a playing movie + Home button (without pausing) = the video keeps playing in a small window
   **in the video's own shape**; tapping it shows the options (settings, close, full screen, previous / play-pause / next).
4. Add the **extra features** MX Player has that Fyleon does not.
5. A v3 plan (this file).

## 2. What MX Player shows in the recording (what we compared)

| MX Player (recording) | Fyleon before v3 | v3 |
|---|---|---|
| Tool row under the top bar: Equalizer, Speed (1X), Screenshot, Background play, Screen rotation, more `>` | only bottom buttons | **Quick tools row** (scrolls, customisable) - code written |
| Second page of tools: Night mode, Customise items, Shuffle, Loop, Mute, Sleep timer, A-B repeat, Mirror mode, Vertical flip, Audio effect | Shuffle, Loop, Sleep in menus; no Mute / A-B / Mirror / Flip / Night | **all added** - code written |
| "Tap or long-press and drag the icon to add/remove menu" dialog | no | **Customise tools** sheet: tick + drag to reorder, Reset - code written |
| "Continue from where you stopped. START OVER" | "Resumed at 0:24 - Start over" banner (v1) | kept |
| Home while playing -> small window in video shape; tap = gear, close, full screen, prev / play / next | PiP only from the menu, no buttons | **Auto pop-up on Home + play / prev / next buttons** - code written |
| HW / HW+ / SW decoder chip | automatic quality / standard engine (v2) | kept (decoder switch = v3.1, see 9) |
| Native ad in the video list, interstitial around playback | native ads in the library, no interstitial in the player | **interstitial after leaving the player** (rules in 5) - code written |
| Lock, previous / play / next, aspect, pop-up button at the bottom | lock, skip, aspect, speed, rotate... | kept |

## 3. Bug fix: the replay button (code written)

Cause: `_ended` was set when the video finished and was only cleared by tapping the replay button (`_togglePlay`).
Seeking (seek bar, double tap, swipe, skip buttons) never cleared it, and the replay button was drawn as an extra layer on top of the normal play/pause button.

Fix (`video_player_screen.dart`):
- `_seekTo()` leaves the ended state when the new position is more than 0.5 s before the end (`replayStillShown()` in `video_models.dart`, unit tested).
- While the controls are visible there is ONE centre button: it shows "Play again" when ended, otherwise play / pause. The big replay button is only drawn while the controls are hidden. They can never be on screen together.
- The "Stop after this video" sleep timer now also shows the controls at the end (that path had forgotten it).

## 4. Pop-up window (picture in picture) like MX Player (code written)

- Setting: Settings > Video player > **"Pop-up window when I press Home"** (default ON).
- Android 12+: `PictureInPictureParams.setAutoEnterEnabled(true)` while a video plays -> Android itself moves the video into the small window when Home / Recents / the gesture is used. Android 8-11: `onUserLeaveHint()` -> `enterPictureInPictureMode()`.
- Window shape = the video's own width:height (`setAspectRatio`, clamped to Android's allowed 2.39:1 .. 1:2.39). Updated whenever the video, play state or queue changes (`_pipSync()`, only sends when something changed).
- Buttons inside the window: **Previous - Play/Pause - Next** (`RemoteAction`s -> broadcast -> `pipControl` -> Flutter). Previous / Next are greyed out when there is no other video in the folder. Android itself adds the gear (app settings), close X and full-screen buttons.
- Closing the window with X pauses the video and saves the position (like MX). Tapping full screen returns to the player and keeps playing.
- In the window only the picture and the subtitles are drawn (no banners, no controls).
- If the user disabled PiP for Fyleon in Android settings, the old v1 rule applies after 1.5 s (audio-only in the background or pause).
- The manual "Picture in picture" menu entry stays.

## 5. Interstitial ads like MX Player (code written)

Rules (owner rule: ads must never block opening a file, never too many):
- Shown only when the user **leaves** the player (Back / close), never before or during playback, never while in the background or in the pop-up window.
- Only if the video really played at least **30 s** (`videoInterstitialMinWatch`), on every **2nd** such exit (`videoInterstitialEvery`), and at least **180 s** after the last full-screen ad (`videoInterstitialMinGap`, minimum 60).
- The normal "after closing a file" interstitial is not counted twice for the same exit.
- Remote keys in the GitHub/Firebase JSON under `ads`: `videoInterstitial` (bool), `videoInterstitialEvery`, `videoInterstitialMinWatch`, `videoInterstitialMinGap`.
- Uses the existing interstitial unit (test ids in debug builds, real id from `config/fyleon_config.json` in release builds).
- Pure rule `AdService.videoAdDue()` is unit tested.

## 6. New tools (code written)

| Tool | How | Engine notes |
|---|---|---|
| Quick tools row | under the top bar, horizontal scroll, accent colour when a tool is on, last item "Customise" | both |
| Customise tools | sheet: tick / untick, drag handle to reorder, Reset; also Settings > Video player | stored in video settings (`tools`) |
| Mute | player volume 0 (phone volume untouched); stays on for the next videos of the session | both (`setVolume` added to both engines) |
| A-B repeat | tap = point A, tap = point B, tap = off; loops between A and B | both |
| Night mode | dark layer over the picture (40 %) | both |
| Mirror / Vertical flip | `Transform` of the picture | standard: sure; quality engine (native SurfaceView): depends on the phone, see risks |
| Screenshot | the frame at the current time, saved as PNG in **Pictures/Fyleon** (MediaStore, no permission) | native `MediaMetadataRetriever` (works for both) |
| Speed sheet | 0.25x - 3x chips | both |
| Background play, Rotate, Sleep timer, Pop-up, Shuffle, Loop, Playlist, Equalizer (Sound & picture) | the existing functions, now also as tools | as before |

## 7. Battery and smoothness (whole app, code written)

- `lib/core/perf/power_manager.dart`: picture memory limited to 64 MB (Flutter default 100 MB), shrunk to 16 MB in the background, cleared on Android low-memory warnings.
- **Battery saver** (Settings > Appearance): Auto (default, follows the phone's battery saver) / On / Off. On = no list entrance animations, very short page transitions.
- Video thumbnails no longer poll every 400 ms while a video is open; they wait for a signal, and never run while Fyleon is in the background.
- Flutter already stops drawing + animations when the app is not visible; the video player keeps its v2 rules (no thumbnail work next to the player).
- Honest: lag can still come from very big folders (first storage scan), huge PDFs and the phone's decoder. Next steps in section 9.

## 8. Device test list (owner)

1. Play a video to the end -> controls stay, centre button = replay. Drag the seek bar back -> centre button = play; tap it -> plays; NO second replay button anywhere.
2. Same with "Stop after this video" sleep timer.
3. Play a wide video, press Home -> small wide window; play a tall (reel) video, Home -> tall window. Tap the window: prev / pause / next work. X = stops; full screen = continues.
4. Settings > Video player > pop-up OFF -> Home = old behaviour (background audio or pause).
5. Quick tools: mute, A-B repeat (A at 0:10, B at 0:20 -> loops), night, mirror, vertical flip (on both engines: Video details shows the engine), screenshot (check Gallery > Pictures/Fyleon), speed, customise (untick + reorder + Reset).
6. Watch a video 40 s, Back -> second time an interstitial (debug build = Google test ad). Watch 10 s, Back -> never an ad.
7. Settings > Battery saver On -> lists appear without animation.

## 9. Next (v3.1+, planned)

- Decoder chip HW / HW+ / SW like MX (force software decoder in Media3 `MediaCodecSelector`) - planned.
- Pop-up window inside the app (floating over other Fyleon screens, not only over other apps) - planned.
- Gesture to zoom the pop-up window size is Android's own (pinch on the window).
- Audio delay, audio boost presets per video, chapters, network streams, cast - planned (see VIDEO_V2_PLAN section 12).
- Screenshot of the exact screen with subtitles and colour enhancement (needs a frame copy from the surface) - planned.

## 10. Risks for the first build (send the CI log)

- Kotlin: `RemoteAction`, `PictureInPictureParams.Builder.setAutoEnterEnabled/setSeamlessResizeEnabled` (API 31 guarded), `ContextCompat.registerReceiver(..., RECEIVER_NOT_EXPORTED)` (androidx.core 1.13.1), `MediaStore.Downloads` (API 29 guarded).
- Mirror / flip on the quality engine: a native SurfaceView inside hybrid composition may ignore the Flutter transform on some phones. If so: switch Sound & picture > an enhancement on (TextureView) or use the standard engine; v3.1 can mirror natively.
- Auto pop-up needs `android:supportsPictureInPicture="true"` (already added by `tool/patch_android.py` in session 15).
