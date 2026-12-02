# MUSIC_PLAN.md - Fyleon Music & Audio Studio, split into phases

Source: `MUSIC_AUDIO_BLUEPRINT.md` (v1.1, 29 Nov 2026, owner's document). This file maps it to the real repo and says what is done.
Work is done phase by phase; every phase ends with a ZIP + HANDOVER.md update. Do NOT re-plan: continue with the first phase that is not DONE.

## Repo audit (blueprint Phase 0, done in session 25)
- Audio today: `just_audio` + `just_audio_background` through `lib/features/viewer/audio_engine.dart` (ONE shared player; videos hand their sound to it for "audio only" / background).
- Video has its OWN native engine: Media3 ExoPlayer in `tool/templates/Media3Engine.kt` (+ `FxChain` = equalizer / bass / boost / virtualizer, already attached to the audio session).
- So a "Universal Audio Engine" is NOT one class yet: music = just_audio (ExoPlayer inside), video = our Media3 engine. Decision for M2/M3: keep both, share ONE settings model (`AudioFxSettings`) + one UI; apply it through `AndroidEqualizer` / `AndroidLoudnessEnhancer` (just_audio) for music and `FxChain` for video. Custom PCM DSP only if the device equalizer is not enough (blueprint 7.2).
- Date facts: `FileItem.added` = file-system change time (NOT MediaStore DATE_ADDED). Labelled honestly as "File time on this phone". Fyleon's own time exists only for recordings / imports (`MusicStats`).
- Ads: `NativeAdTile` (small), `BannerAdWidget`, `AdService`; new `NativeMediaAd` (large, medium template, muted video) added in session 25.

## Phases
| Phase | Blueprint | Content | Status |
|---|---|---|---|
| M0 | Phase 0 | Repo audit (done) + shared **capability / low-performance contract** (`DeviceFacts` -> tier low / mid / high, feature states, "OK, Continue" dialog) | audit DONE; contract DONE in session 26 (`lib/core/capability/capability.dart`, native `deviceInfo`; dialog used by the equalizer). A "Device Compatibility" page is still TODO |
| M1 | Phase 1 | Music library (All / Folders / Recent / Favorites, search, sort, Today / Yesterday / exact date + time, multi-select, mini player), new Music player (centred 10 s back / Play / 10 s forward, speed chip, cover art with branded fallback, details sheet with tags + dates, sleep timer, shuffle / repeat, queue of the folder), tags + cover via native `audioInfo` / `audioArt`, large native ad slots + banner | **DONE in session 25 (code written, not compiled)** |
| M5a | Phase 5 (first part) | Voice Recorder v1 (record / pause / resume / stop, level meter, 4 profiles, recordings list, saved in Recordings/Fyleon) - needed so the Voice Recorder widget has a target | **DONE in session 25 (code written, not compiled)** |
| W | extra (owner request) | Home-screen widgets: Videos, Gallery, Music, Voice Recorder (+ the existing GPS Camera widget, unchanged), "Home widgets" screen with Add buttons | **DONE in session 25 (code written, not compiled)** |
| M2 | Phase 2 | Engine foundations: queue persistence across restarts, gapless / crossfade, A-B repeat, audio focus + noisy route, lock-screen artwork, MediaStore index (real DATE_ADDED), Media3 session check | first part DONE in session 27: real DATE_ADDED from the Android media database (native `audioDates`; order Fyleon time > media database > file time, labelled), "Continue" bar after a restart (`SavedQueue`: queue, song, position; saved every 5 s while the player is open and when it closes), A-B repeat in the player. Audio focus + headphones-unplugged pause: just_audio does both by default (not changed). TODO: crossfade (just_audio has none; needs a second player or a native engine), lock-screen cover (needs the cover written to a cache file), gapless check on real files, saving the position while the screen is closed |
| M3 | Phase 3 | Optional equalizer (OFF by default), presets (built-in + user), per-route profiles, limiter, same panel in the video player | first part DONE in session 26 (music player: phone's own equalizer via just_audio `AndroidEqualizer`, 8 built-in presets stretched over the phone's real bands, per-band sliders = Custom, volume boost 0-6 dB via `AndroidLoudnessEnhancer`, saved on the phone). TODO: user-named presets, per-route (speaker / headphones) profiles, limiter, panel in the video player |
| M4 | Phase 4 | Audio editor: waveform, trim / cut / split, merge, mix, fades, normalise, convert, extract audio from video; safe large-file export (temp file, validate, rename) + export / result screens with native ads | first part DONE in session 28: waveform (native peaks), trim with start / end handles, preview of the selected part, fade in / out, volume change + Normalise, save as a NEW .m4a (AAC 96 - 256 kbps) with progress + Cancel, written to a `.part` file and renamed when finished, result screen (Play, Share, Edit again, large native ad + banner; no ad while saving). Engine: `tool/templates/AudioEditor.kt` (MediaExtractor + MediaCodec decode -> fade / gain -> AAC encoder -> MediaMuxer), no extra library. TODO: cut a middle part out / split, merge, mix, convert to MP3 / FLAC / WAV / Opus (needs a licence-checked encoder or WAV writer), extract audio from video, undo history, post-export interstitial with cooldown |
| M5b | Phase 5 (rest) | Recorder pro: microphone foreground service + ongoing notification with Pause / Resume / Stop, recovery of interrupted recordings, custom profiles, external mic, storage warning | first part DONE in session 30: `RecordingService` (foreground service, microphone type) + visible notification with chronometer and Pause / Resume / Stop; recording continues with the screen off or the app in the background; tap on the notification opens the recorder; swiping the app away stops the service; hidden working files left by an interrupted recording are offered for Recover / Delete. TODO: custom profiles, external / USB mic choice, low-storage warning, auto-stop on low storage |
| M6 | Phase 6 | Offline voice enhancement: DSP first (high-pass, hum / hiss, speech EQ, compressor, normalise), A-B preview. ML model only after a licence check | TODO |
| M7 | Phase 7 | Spatial: Android Spatializer detection, Dolby only when really detected; "Fyleon Spatial Sound" separate | TODO |
| M8 | Phase 8 | Ads final: centre-tile native ad option, export-progress + result screens (large native + banner), post-export interstitial with cooldown | TODO |

## What session 25 decided (so the next chat does not re-ask)
- Player: ads can never cover controls: seek bar, transport and banner are PINNED at the bottom, only the middle scrolls. Large native slots: remote `ads.musicNativeSlots` 0-2 (default 1); height < 640 = none, < 900 = one, else up to two. The centre media tile is ALWAYS the cover (or Fyleon default art); a native ad in the centre tile is M8.
- No interstitial on the music player or the recorder (music may keep playing; recording must never be interrupted). Interstitial after export comes with M4 / M8.
- Music keeps playing when the player screen is closed; the library shows a mini player; "Settings > Background play" still pauses on leaving the app when switched off.
- Recorder v1 records only while Fyleon is on the screen; leaving the app PAUSES it with a message (no hidden recording). The service + notification is M5b.
- Recorder writes to a hidden working file and renames it when stopped (a crash cannot leave a broken file in the list; recovery is M5b).
- Recordings get a Fyleon time (`fyleonRecording`) so "Today · 10:13 AM" is the true recording time.

## Honest limits (blueprint section 3 still applies)
- External-app / system-wide EQ: not promised. Dolby Atmos: only with a real detected path / licence. No paid AI / cloud.
- FFmpeg-based tools (ffmpeg_kit was retired and is GPL-heavy): for M4 prefer Android `MediaExtractor` / `MediaCodec` / `MediaMuxer` (trim, merge, AAC / WAV); MP3 / FLAC / Opus encoding needs a licence-checked library - decide in M4.
- Nothing of M1 / M5a / W has been compiled or run. CI first, then a real phone.

## Device test list (session 25 work)
Music: Files > Audio opens the library; Today / Yesterday groups; search; sort; tap a song = player with cover or default art; 10 s buttons; speed; shuffle / repeat; close the player = music continues + mini player; sleep timer; Details sheet; favorite / share / trash; banner; large native ad under the toolbar (test ads in a debug build).
Recorder: widget or tile opens it; permission question; start / pause / resume / stop; leave the app while recording = paused; file appears in Recordings/Fyleon with "Today" time; play it; delete it.
Widgets: Files > Home widgets > Add (or long-press home screen > Widgets > Fyleon); four new widgets show the Fyleon logo; tap opens Videos / Gallery / Music / Recorder directly, also when Fyleon is closed; the GPS Camera widget still works.
