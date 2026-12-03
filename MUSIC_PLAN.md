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
| M3 | Phase 3 | Optional equalizer (OFF by default), presets (built-in + user), per-route profiles, limiter, same panel in the video player | first part DONE in session 26 (music player: phone's own equalizer via just_audio `AndroidEqualizer`, 8 built-in presets stretched over the phone's real bands, per-band sliders = Custom, volume boost 0-6 dB via `AndroidLoudnessEnhancer`, saved on the phone). session 31: **my presets** (save the current band settings under a name, up to 20, long-press to delete; a preset only fits a phone with the same number of bands). session 32: **separate settings for speaker / wired headphones / Bluetooth** (switch in the equalizer panel; the player checks the output every 4 s and switches the settings; native `audioRoute`). TODO: limiter, panel in the video player |
| M4 | Phase 4 | Audio editor: waveform, trim / cut / split, merge, mix, fades, normalise, convert, extract audio from video; safe large-file export (temp file, validate, rename) + export / result screens with native ads | parts 1 + 2 DONE (sessions 28 + 31): waveform, trim, preview, fades, volume + Normalise, **Keep / Cut it out / Split** modes, **Merge** (library multi-select, drag order, silence between songs, whole-result fades + volume, different sample rates / mono-stereo converted automatically), **extract audio from a video** (Music > Tools), save as **M4A (AAC 96-256 kbps) or WAV**, progress + Cancel, `.part` file renamed when finished, result screen with Play / Share per file + large native ad + banner. Engine: `AudioEditor.exportSegments` (decode -> convert -> fade / gain -> AAC or WAV writer). TODO: mix / overlay two tracks, MP3 / FLAC / Opus output (needs a licence-checked encoder), undo history, post-export interstitial with cooldown (M8) |
| M5b | Phase 5 (rest) | Recorder pro: microphone foreground service + ongoing notification with Pause / Resume / Stop, recovery of interrupted recordings, custom profiles, external mic, storage warning | first part DONE in session 30: `RecordingService` (foreground service, microphone type) + visible notification with chronometer and Pause / Resume / Stop; recording continues with the screen off or the app in the background; tap on the notification opens the recorder; swiping the app away stops the service; hidden working files left by an interrupted recording are offered for Recover / Delete. session 31: **free-space guard** (shows free space + minutes left for the chosen quality, refuses to start under 50 MB, warns under 300 MB, auto-stops and saves when the phone gets almost full while recording). TODO: custom profiles, external / USB mic choice |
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

## Extra features done in session 31 (not in the blueprint phases)
- **Playlists**: new "Playlists" tab; create / rename / delete, add songs from selection or the player menu, drag to reorder, swipe to remove, play / shuffle; stored on the phone, a song whose file is gone is shown greyed.
- **Lyrics**: "Lyrics" chip in the player reads `<song name>.lrc` next to the song (nothing is downloaded); synced lines follow the music and tap = jump; plain text files work too.

## Session 32 additions
- **Browse tab** (replaces "Folders"): Folders / Albums / Artists. Albums and artists are built from the song tags, which are read in the background 8 at a time (progress line); same name in any letter case = one group; songs ordered by track number; unknown album / artist last; tap = songs of the group with Play / Shuffle.
- **Player**: Queue sheet ("Up next", tap = jump), Speed and pitch sheet (0.5-2x, pitch 0.7-1.4), Skip silence switch, **sleep timer now lives in the engine** (keeps counting when the player screen is closed) and **fades the last 15 seconds**.
- **Playlists**: share as an `.m3u` file; import an `.m3u` / `.m3u8` file (relative paths, file:// addresses, Windows paths by file name; web streams skipped).
- **Recordings list**: Edit audio, Rename (keeps its real recording time), Share, Delete.
