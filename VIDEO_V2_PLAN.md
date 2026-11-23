# VIDEO PLAYER v2: complete plan (quality engine, 6K, picture + sound enhancement)

Package `com.fyleon.app` | Written 17 Nov 2026 | Status words: `planned` -> `code written` -> `CI passed` -> `device tested` -> `known limitation`.
Everything marked **code written** below was written in session 15 and NOT compiled or run yet (no Flutter / Android SDK where the code is written). The device test list is in section 10.

---

## 1. What the owner asked for

1. Video v2 after v1 works (v1 works since session 14).
2. More video quality support, **at least 6K**, and audio as good as it can be.
3. Change the quality from inside the app.
4. Low-quality videos and audio should look and sound **as good as possible**.
5. Delete the playback log made for debugging. (**done**: log, status line and lifecycle log are gone.)
6. A complete v2 plan (this file).

## 2. Honest limits first

- **6K / 8K is decided by the phone's decoder, not by the app.** Fyleon can only (a) never block a video, (b) use the best decoder, (c) tell the owner clearly what the phone can do. It now reads the biggest picture each decoder handles (`MediaCodecList`) and says so ("this video is 6144x3456, this phone's HEVC decoder handles up to 4096x2176").
- **"Make bad quality look good" cannot create detail that is not in the file.** What is possible and is built: contrast, brightness, colour, saturation presets and sliders; "Smart sound" (EQ shape, bass, width, loudness). Real sharpening / denoising / AI upscaling needs a shader pipeline (v2.1, section 12).
- **No software audio/video decoders for DTS, TrueHD, AC-3 etc.** inside the app yet. Android's own decoders are used. When a codec is missing the player says so ("No sound: this phone cannot decode DTS audio"). FFmpeg-based decoders are a native engine (Format Packs kind N, see `FORMATS_BLUEPRINT.md` 3.3) and need an owner decision.
- Hardware decoders differ per phone. A video that plays on one phone can lag on another. The notices explain when software decoding is used.

## 3. Two engines, one player

```
                    VideoPlayerScreen (Flutter UI: gestures, controls, subtitles, queue, resume)
                                  |
                           FyController   (common interface: value, play, pause, seek, tracks, effects...)
                      /                          \\
      NativeFyController  (quality engine)     VideoPlayerAdapter  (standard engine)
      Kotlin: Media3 ExoPlayer                 the video_player plugin (what worked in v1)
      picture: SurfaceView / TextureView
```

- **Quality engine** (`tool/templates/Media3Engine.kt` -> copied next to MainActivity by `tool/patch_android.py`, dependency `androidx.media3:media3-exoplayer:1.5.1` only): its own ExoPlayer; the picture is a native **SurfaceView** inside a Flutter hybrid-composition platform view, so the phone's display hardware scales the picture (best quality, lowest battery, HDR path). Flutter draws the buttons on top.
- **Standard engine**: the v1 player, kept as the safety net.
- **Automatic fallback** (the owner never has to switch): the quality engine is asked first (setting on by default). The player drops to the standard engine, at the same position, when
  1. the engine is missing or fails to start,
  2. no first picture was drawn within 6 s while it plays (a black surface),
  3. the engine reports an error while playing.
  If the standard engine also fails the error screen explains why (codec, 6K, damaged file...).
- Why only `media3-exoplayer` is declared: every other media3 module comes along at one consistent version, also when the video_player plugin brings a newer one.

## 4. Quality: what the owner can do

| Feature | How | Engine | Status |
|---|---|---|---|
| Biggest decodable size shown | `MediaCodecList` capabilities in "Video details" and a warning banner | both | code written |
| 4K / 6K / 8K playback | the phone's decoder through ExoPlayer; decoder fallback enabled (hardware first, software when it exists) | quality (and standard) | code written, phone dependent |
| HDR10 / HLG / Dolby Vision shown | read from the stream (`colorInfo`); shown in details | quality | code written |
| Choose the picture stream | "Sound & picture" > PICTURE list (for files with several pictures) | quality | code written |
| Picture size limit | Best / 2160p / 1440p / 1080p / 720p / 480p (`setMaxVideoSize`; only matters for multi-size files) | quality | code written |
| Picture enhancement | Original, Auto enhance, Vivid, Cinema, Bright, Custom (contrast, brightness, colour) | quality: TextureView + GPU colour matrix; standard: `ColorFiltered` | code written |
| Aspect modes, zoom, pan | Fit, Fill, Stretch, Original, 16:9, 4:3; pinch zoom | both | v1, kept |
| Picture in picture | More > Picture in picture (Android 8+) | both | code written |

Picture surface choice: Original picture = **SurfaceView** (best). While an enhancement is on = **TextureView** (a colour matrix cannot be applied to a SurfaceView). The player recreates only the small view when you switch; the video keeps playing.

## 5. Audio: what the owner can do

| Feature | How | Status |
|---|---|---|
| Choose the sound track | "Sound & picture" > SOUND list (language, codec, Stereo / 5.1 / 7.1, kHz) | code written |
| Smart sound (one switch) | EQ shaped per band (+3 dB lows, +1.5 / +1 dB mids, +2.5 dB presence, +2 dB air), bass boost 250, surround feel 300, +4 dB loudness | code written |
| Volume boost | 0 to +12 dB (LoudnessEnhancer), capped at 15 dB total | code written |
| Equalizer | the phone's own bands + presets; own band levels | code written |
| Bass boost, surround feel | `BassBoost`, `Virtualizer` when the phone supports them | code written |
| Skip silence | `ExoPlayer.setSkipSilenceEnabled` | code written |
| Headphones unplugged = pause | `setHandleAudioBecomingNoisy` | code written |
| Audio focus, calls, other apps | `setAudioAttributes(..., handleAudioFocus = true)` | code written |
| Background / audio only | hand-over to the audio engine with notification (v1 behaviour kept) | v1, kept |
| Missing audio decoder | banner "No sound: this phone cannot decode ..." | code written |

Audio files (music) use `just_audio`; their equalizer / smart sound is part of Music v1 (`FULL_FEATURE_PLAN.md` 5.5), not of this video work.

## 6. Subtitles

v1: external SRT / VTT / ASS-SSA (auto sidecar, choose file, delay, size, colour, outline, background).
v2 adds: **subtitles inside the video** (text tracks of MKV / MP4: listed in the subtitle sheet under "Inside the video", shown by the same subtitle layer, same style settings). Choosing an external file switches the inside one off (no double subtitles).
Not yet: picture-based subtitles (PGS / VobSub), ASS styling (colours, positions), subtitle delay for inside tracks.

## 7. UI

```
PLAYER (controls visible)
+------------------------------------------------------+
| <  holiday.mp4  3/12             [CC] [*][share][...]|
|                                                      |
|            (picture: native surface)                 |
|                <<10  [ > / || ]  10>>                |
| 0:12 =====o--------------------------- 3:45          |
| [lock][Fit][1.0x][rotate][repeat][shuffle]           |
| [Sound&picture][audio only][... more]                |
+------------------------------------------------------+
More: details, playlist, picture in picture, sleep timer, previous / next frame, player settings

SOUND & PICTURE (bottom sheet)             SUBTITLES (bottom sheet)
+--------------------------------------+   +--------------------------------------+
| Sound & picture                      |   | [x] Show subtitles                   |
| (i) Quality engine is playing...     |   | INSIDE THE VIDEO  ( ) English ( ) Guj|
| PICTURE                              |   | NEXT TO THE VIDEO ( ) movie.gu.srt   |
|  ( ) 3840x2160 30fps H.265 HDR10     |   | Choose a subtitle file...            |
|  Size: [Best][2160p][1080p][720p]    |   | Delay [-1s][-100][+100][+1s] Reset   |
|  [Original][Auto][Vivid][Cinema]...  |   | Size / colour / outline / background |
| SOUND                                |   +--------------------------------------+
|  (o) Gujarati AAC Stereo 48 kHz      |
|  Smart sound            [on]         |
|  Volume boost  +4 dB  --o------      |
|  Equalizer [on] [presets] [bands]    |
|  Bass boost / Surround feel          |
|  Skip silence                        |
+--------------------------------------+
```
No ads on the player screen or its sheets.

## 8. Settings (Settings > Media > Video player)

Engine: **Quality engine (recommended)** switch. Playback: skip time, resume, auto next, keep screen on, default picture size, rotation (default: leave to the phone), hide system bars (off by default), controls hide time, background sound. Gestures: all individually. Subtitles: size, outline, background, position, auto-load. Data: thumbnails on/off, clear thumbnails, clear watch history. "Sound & picture" choices are saved per phone (not per video) in the same settings.

## 9. Files (what lives where)

```
tool/templates/Media3Engine.kt      native: FyPlayer (ExoPlayer, tracks, effects, colour), FyVideoView, factory, Media3Engine (channel "fyleon/video")
tool/templates/MainActivity.kt      registers the engine, PiP (enterPip + pipChanged), decoder capabilities (sizes)
tool/patch_android.py               copies Media3Engine.kt, adds the media3 dependency, supportsPictureInPicture
lib/features/video/engine/
    fy_models.dart                  FyValue, FyTrack (describe), FxInfo, describeNativeError   (pure, tested)
    fy_controller.dart              FyController, VideoPlayerAdapter, openController (engine choice)
    native_engine.dart              NativeFyController (events), NativeVideoView (platform view)
lib/features/video/video_models.dart  VideoFx, EnhancePreset, buildAudioFx, enhanceColorMatrix, languageName, picture limits
lib/features/video/video_quality_sheet.dart   the "Sound & picture" sheet
lib/features/video/video_player_screen.dart   the screen (engine fallback, PiP, embedded subtitles, decoder notices)
test/video_v2_test.dart             enhancement, sound effects, tracks, decoder sizes
```

## 10. Device test list (v2)

1. Open the 5.9 MB video: picture + sound, buttons, gestures. The details sheet says "Engine: Quality engine (Media3)".
2. Quality engine fallback: turn the switch off in settings = the standard player works as in v1.
3. A 1080p, a 4K and (if you have one) a 6K / 8K file: plays, or the notice names the phone's limit.
4. An HEVC (H.265), a VP9 and an AV1 file.
5. A file with two sound tracks and one with subtitles inside (MKV): choose in the sheets.
6. Sound & picture: Auto enhance / Vivid (the picture changes), Smart sound, Volume boost, Equalizer, Bass boost. Switch enhancement back to Original: the picture stays smooth (view switches back).
7. Picture in picture: enter, play, tap to return. Lock the screen while it plays: sound continues.
8. Leave the app while a video plays: sound continues (audio-only hand-over).
9. Rotate, zoom, aspect modes, subtitles (external + inside), resume, next / previous, sleep timer.
10. An unsupported file and a 0-byte file: clear messages.
Send screenshots for anything black, laggy or without sound (the details sheet shows engine, decoder, biggest size).

## 11. Risks (and what protects the owner)

| Risk | Protection |
|---|---|
| Kotlin / Media3 code does not compile | only stable Media3 APIs, one dependency; if CI fails the log shows the exact line |
| Platform view draws black on a phone | first-picture guard (6 s) -> standard player at the same position |
| Engine crashes / throws | every native call wrapped, errors come back to Dart, fallback |
| Picture enhancement slow at 4K+ | only when switched on; TextureView path; switch off returns to SurfaceView |
| Sound effects not supported by a phone | each effect is created separately; missing ones are hidden in the sheet |
| Hybrid composition + Flutter overlay performance | overlay is only the buttons; the controls are removed (not faded) when hidden |

## 12. Roadmap after v2

**v2.1 (needs decisions / more native work)**
- Sharpening, denoise, deband, better scaling (custom GL shader pipeline on the native engine, or an mpv-based optional engine).
- FFmpeg software decoders (DTS, TrueHD, AC-3, rare video codecs) as an optional engine: store rules in `FORMATS_BLUEPRINT.md` 3.3.
- Subtitles: picture subtitles (PGS / VobSub), ASS styling, delay for inside tracks. Audio delay.
- Chapters, frame-accurate seek bar thumbnails, A-B repeat, bookmarks.
- Audio equalizer for music files (Music v1).

**v3**: network streams (HTTP / HLS / DASH) with real quality switching, SMB / SFTP / WebDAV / DLNA, casting, trim / extract / convert tools. (`FULL_FEATURE_PLAN.md` 5.3).

## 13. Removed in this session
The "Playback log" (with Copy), the status line on the picture, the lifecycle log and their settings. The decoder notices, stall watchdog and details sheet stay (they help the owner, not only us).
