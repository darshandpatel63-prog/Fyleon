# Fyleon Music & Audio Studio — Detailed Product and Technical Blueprint

**Product:** Fyleon (DD Tech Labs Hub)  
**Module:** Fyleon Music / Audio Studio  
**Document type:** Product requirements + technical implementation blueprint  
**Version:** 1.1  
**Updated:** 29 November 2026  
**Status:** Approved direction for planning; implementation details must be verified against the existing Fyleon repository before code changes.

---

## 1. Purpose and Product Vision

Upgrade Fyleon's current basic music player into a unified, local-first audio experience that includes:

1. A capable music player with background playback.
2. An optional, user-controlled equalizer and sound-effects panel.
3. One shared audio-processing architecture for Fyleon's music and video playback.
4. Audio editing tools (cut, trim, merge, mix, clean, convert and extract).
5. A high-quality voice recorder with configurable recording profiles.
6. Offline-first voice and audio enhancement. No paid AI API, paid cloud inference, or mandatory online AI service.
7. Device-aware Dolby Atmos / spatial-audio support, without falsely claiming Dolby functionality on unsupported or unlicensed devices.
8. Carefully placed AdMob banner, native and interstitial ads that do not interrupt playback, recording or an active export.
9. Accurate audio-library dates, including Today, Yesterday, exact date and time added.

The module must remain understandable and usable as a normal player. Advanced processing is optional: users who do not want an equalizer, enhancement or studio tools must be able to use ordinary playback without configuring anything.

## 2. Confirmed Product Decisions

The following are user-approved requirements and should be treated as product decisions:

- Build a stronger Music experience rather than keeping the current basic player.
- Include built-in equalizer presets and allow users to create, edit, rename, save, duplicate and delete their own presets.
- Equalizer is **optional**, not compulsory. It is bypassed/off by default until the user enables it.
- Include volume, bass, treble, midrange and other useful audio controls, with safe limits and clipping protection.
- Use one **Universal Audio Engine** across Fyleon's music player, video player, recorder and audio tools wherever the processing path makes sense.
- Detect device capabilities before showing each hardware-, codec-, effect- or performance-dependent feature. Unsupported controls/modes must not appear in the normal feature UI.
- On a technically supported but low-performance device, keep the relevant advanced feature available but require an explicit warning dialog and the user's **OK / Continue** tap before starting a high-load operation.
- Allow the equalizer and enhancement features to work on Fyleon's own music and video playback.
- Investigate external-app/system-wide equalizer compatibility, but do not promise it on every Android phone. Device/OEM support and Android restrictions must be detected honestly.
- Include Dolby Atmos support as a capability-detected integration goal. Use licensed Dolby technology or a device's approved built-in decoder where available. Do not label an imitation surround effect as Dolby Atmos.
- Include audio cut, trim, split, merge, mix, noise reduction/cancellation, voice enhancement and other useful editing tools.
- Include a powerful voice recorder with quality/performance settings that the user can adjust.
- AI enhancement must not depend on paid APIs or a paid cloud service. Use offline DSP first; add an on-device model only after its model-weight licence, size, performance and redistribution rights have been checked. If no suitable legally reusable model is available, do not add that AI feature yet.
- Recording must remain transparently indicated by Android and by Fyleon. No stealth recording mode and no bypass of Android microphone indicators or required recording disclosures.
- Show audio item grouping such as Today and Yesterday, and show the exact date and time when a file was added to Fyleon / the device library.
- Use the supplied player screenshot as a layout reference.
- Player-screen advertising may use large native-ad media areas in the blank upper area, the centre artwork area and the lower blank area, plus a bottom banner slot. Native media may be video **or** image; do not force video-only inventory.
- When an ad is unavailable or there is no internet, show the song's actual album artwork where available, otherwise show Fyleon's default artwork. Do not leave the centre artwork area blank.
- On the export-progress screen, provide large native-ad areas above and below the progress region, plus a bottom banner where the screen layout permits.
- The result/open/share screen may show a large native ad media area and a bottom banner, while keeping the real Open and Share actions prominent and separate from ad click targets.
- Move playback controls into a centred horizontal row: 10-second back, Play/Pause, 10-second forward. Place playback speed in a clear nearby position.
- Ads must not cover, interrupt or make it difficult to use playback controls, recording controls, editing controls or file-export controls.

## 3. Scope and Non-Goals

### In scope

- Local audio discovery, indexing and metadata display.
- Local file playback and background playback.
- Playback controls and queue/playlist management.
- Optional equalizer and audio effects.
- Video playback using the same applicable audio-processing layer.
- Device capability and performance detection for audio effects, spatializer, Dolby codecs, recording/encoding modes and resource-intensive processing.
- Offline audio editing and export.
- Microphone recording with transparent foreground-service behaviour.
- Optional offline speech/noise enhancement.
- AdMob placements described in this document.

### Not promised by this blueprint

- A third-party app cannot universally modify every other app's audio output on every Android device merely because the user grants a normal permission. External-app equalizer support is conditional on Android/OEM support.
- Fyleon must not capture or modify another app's audio by abusing Accessibility, screen capture, microphone recording or other unrelated permissions.
- Dolby Atmos is not a generic equalizer toggle. Actual Dolby decoding/processing depends on content format, device decoder, integration path and applicable Dolby licence/approval.
- An offline AI model cannot recover speech information that was never captured. Enhancement can reduce some noise and improve intelligibility, but cannot guarantee studio-quality restoration of every bad recording.
- No guarantee that every phone supports every sample rate, bit depth, channel count, codec or audio effect.
- No stealth recording, hidden microphone use, hidden recording service or bypass of Android's microphone privacy indicator.
- No paid cloud AI, paid API dependency or mandatory account/server for local audio processing.

---

## 4. Player Screen — Screenshot-Based UI Specification

The supplied screenshot shows the current Fyleon audio detail/player view. Preserve the useful file information and the general simple layout, but use the marked blank areas more intelligently and centre the transport controls.

### 4.1 Top app bar

Keep the existing useful actions:

- Back.
- Truncated file/song title.
- Favourite/star.
- Share.
- Information/details.
- More menu.

The toolbar must not be pushed down by an ad. The top native-ad slot begins below the toolbar.

### 4.2 Upper large native-ad area

Use the blank area marked above the artwork as an optional native-ad placement.

- Preferred media container: landscape 16:9 or the closest supported responsive size.
- On a typical portrait phone, calculate the media height from the available width; do not hard-code a single phone's pixel dimensions.
- Keep the ad disclosure/AdChoices and the required native assets (headline, advertiser/icon, body and CTA as supplied) within a compliant native-ad layout.
- Request a landscape media aspect ratio where supported by the SDK, but do not assume the returned creative must match the requested ratio.
- If there is no fill, no internet, the user has disabled ads, or the consent state does not permit a request, collapse the unused ad slot or use the layout's natural spacing. Do not show a broken/empty ad frame.

### 4.3 Centre artwork / native media tile

The central artwork position marked in the screenshot becomes a reusable **Centre Media Tile**:

1. When an eligible native ad is loaded and this placement is selected, the tile can show the ad's MediaView.
2. If the native ad's main media is video, display the video in its natural/SDK-reported aspect ratio inside the responsive media tile.
3. If the native ad's main media is an image, display the image in the same media tile without stretching or distorting it.
4. If there is no ad, show the song's embedded/associated album artwork.
5. If the song has no artwork, show Fyleon's branded default music artwork.
6. If metadata/artwork extraction fails, use a safe fallback icon, not a blank square.

The ad tile must be clearly recognisable as an ad and must not imitate the Play/Pause or other player controls. Ad click handling must be confined to the native ad view registered with the ad SDK.

**Playback-audio rule:** a native-ad video must not unexpectedly interrupt the user's music. Configure supported native video options to start muted where possible. Never take audio focus from the music player just to play an in-feed ad. If the SDK/device cannot keep the ad silent without disrupting playback, use an image creative or do not display that video creative in the active player view.

### 4.4 Song information section

Retain and improve the information shown below the artwork:

- Song/file title.
- Artist and album, when available.
- File extension/container (for example M4A).
- File size (for example 78.9 MB).
- Duration.
- Optional bitrate, sample rate, channels and codec details in the Info sheet.
- A clear background-playback status only when relevant; do not use it as a permanently repeated label if it adds no information.

Long filenames must wrap or ellipsise cleanly and remain available in the Info screen. The file must continue to play if the player view is closed, subject to Android background-playback rules.

### 4.5 Lower large native-ad area

Use the second blank region marked below the song information and above the seek bar as another optional native-ad placement.

- Use the same responsive media-area approach as the upper slot.
- Prefer landscape 16:9 media where inventory permits.
- Image and video creatives are both acceptable.
- If no fill is available, collapse the slot rather than reserving a large empty white space.
- The area must never overlap the seek bar or transport controls.

### 4.6 Seek bar and centred transport controls

Keep the playback timeline readable:

- Current playback position on the left.
- Seek slider in the centre.
- Total duration on the right.
- Seek interaction must remain smooth and must not accidentally trigger an ad.

Place the transport controls in one centred horizontal group:

`[ 10s Back ]  [ Play / Pause ]  [ 10s Forward ]`

- Play/Pause is the largest and visually primary control.
- 10-second back and forward controls have matching size and spacing.
- The complete control group is horizontally centred on the screen, not pushed to the left or right edge.
- Playback speed (for example 1.0x) appears as a separate compact selector close to the transport row, preferably to the right or directly below depending on available width.
- On narrow devices, use a responsive layout that keeps all three transport controls visible and tappable.
- Do not put ads between or behind the controls.

### 4.7 Bottom banner ad and system navigation inset

- Keep one anchored adaptive banner slot at the bottom where enabled and permitted.
- Reserve the correct space so the banner cannot cover the transport controls or Android navigation bar.
- Follow the actual SDK-reported/adaptive size, not a hard-coded image size.
- When no ad is filled, remove the reserved ad height so the UI does not leave an unnecessary blank strip.

### 4.8 Recommended slot management

The player can support all three native-ad locations (upper, centre and lower) plus the banner slot, but it should not automatically cram every large native ad into every short screen on every visit.

Recommended behaviour:

- Make the three native locations independently configurable in the ad-placement layer.
- Use a layout/eligibility policy so the screen does not become more advertisement than player.
- Start with a conservative default, such as at most two large native placements visible on one player screen at a time, plus the bottom banner when appropriate.
- Keep the centre artwork fallback available at all times.
- If the screen is short, hide/collapse one or more native slots before shrinking the playback controls.
- Do not refresh/reload an ad repeatedly while the user is interacting with the player.

---

## 5. Music Player Features

### 5.1 Core playback

- Play, pause, resume and stop.
- Seek and scrubbing.
- 10-second backward and forward seek buttons.
- Playback speed control, with a useful range selected after UX/device testing.
- Optional pitch-preserving speed change where supported by the processing engine.
- Repeat one, repeat all, shuffle and queue.
- Gapless playback where the source format and decoder permit it.
- Crossfade with adjustable duration, optional and off by default.
- A-B repeat for repeating a selected segment.
- Sleep timer: stop after a duration or after the current track.
- Remember last playback position for eligible long-form audio.
- Resume playback after a temporary interruption when appropriate.
- Audio focus handling, ducking and noisy-audio-route handling (for example unplugged headphones).
- Headset, Bluetooth, lock-screen and notification playback controls.
- Queue persistence across app restarts.

### 5.2 Library and discovery

- All songs.
- Folders.
- Albums and artists when metadata exists.
- Recently added.
- Recently played.
- Most played (optional local count).
- Favourites.
- Playlists.
- Large files / long recordings filters (optional).
- Search by title, artist, album, filename and folder.
- Sort by title, artist, duration, size, date added and last played.
- Multi-select actions: add to queue, playlist, share, delete (with confirmation), move/copy where Storage Access Framework permissions allow.

### 5.3 Queue and playlist management

- Add one or multiple songs to queue.
- Play next / add to end.
- Reorder queue with drag-and-drop.
- Remove a queue item.
- Save queue as playlist.
- Rename, duplicate and delete playlists.
- Import/export playlist formats where technically supported.
- Preserve playlist references safely when files are moved, renamed or removed.

### 5.4 Lyrics and metadata

- Read embedded lyrics when present.
- Support timed/synchronised lyrics when the file includes them and the format/library supports them.
- Do not require online lyric services.
- Show and edit common metadata where safe: title, artist, album, genre, track number and artwork.
- Preserve original metadata in a backup/undo path before editing.

### 5.5 Playback visualisation

- Optional waveform, spectrum analyser or simple visualiser.
- Visualisation must not consume significant CPU while the screen is off.
- Automatically lower visualiser frame rate when battery saver or thermal limits are active.

---

## 6. Universal Audio Engine

### 6.1 Architecture goal

Create one shared Fyleon audio architecture instead of implementing unrelated effects separately in each feature. The same settings and processing concepts should be available to music playback, video playback, recording and offline editing where appropriate.

The shared engine must not mean every file is forced through every effect. Each module chooses an audio pipeline and the user chooses which optional processing is enabled.

### 6.2 Suggested logical pipeline

**Playback path:**

`File / URI → Format & Codec Detection → Decoder → Optional Preamp / Gain → Optional EQ → Optional Tone Controls → Optional Dynamics / Compressor → Optional Spatial Processing (if supported) → Limiter / Clipping Guard → Audio Output`

**Recording path:**

`Microphone → Input Level / Device Capability Check → Optional High-Pass Filter → Optional Noise Suppression → Optional De-Reverb → Optional Voice EQ → Optional Compressor → Limiter → Encoder → Local File`

**Offline editing path:**

`Source URI → Decode → Non-destructive Edit/Effects Graph → Preview → Render/Encode to New Output File`

**Video path:**

`Video Demuxer → Audio Decoder → Shared Playback Effects → Audio Output`

Video playback must remain synchronised. Changing an audio effect must not cause video frames to stall or audio/video drift.

### 6.3 Engine requirements

- Shared settings model and processing graph.
- Per-module enable/bypass state.
- Per-output-device profile support where reliable device identity is available.
- Route-change handling when wired headphones, Bluetooth, USB DAC or speaker output changes.
- Capability detection before enabling an effect.
- No effect should crash playback if the device does not support it.
- Safe defaults and a one-tap Reset to Flat / Original.
- A limiter or equivalent protection on boosted playback paths.
- Audio processing performed off the UI thread.
- No blocking disk/network work in the real-time audio callback.
- Proper lifecycle cleanup when playback ends or the audio session changes.
- Do not keep a high-power audio engine running after playback or recording ends.

### 6.4 Suggested Android technology direction

- Use AndroidX Media3 ExoPlayer for playback and video where it fits the existing Fyleon architecture.
- Use Media3 MediaSessionService (or MediaLibraryService if a library session is appropriate) for background playback and system media controls.
- Use the ExoPlayer audio session ID for effects that attach to the app's playback session.
- Use custom PCM DSP where consistent cross-device controls are required and where the performance/codec path supports it.
- Consider Oboe/AAudio for advanced low-latency recording or real-time audio processing only where a native engine is justified.
- Avoid adopting legacy OpenSL ES for a new native audio implementation.
- Keep codec decoding, editing and encoding modules isolated behind interfaces so the app can change libraries without rewriting the player UI.

The exact dependency versions must be selected after inspecting Fyleon's current Gradle/build configuration and checking the latest stable AndroidX Media3 and audio-library versions. Do not blindly copy old versions from examples.

### 6.5 Device Capability, Feature Visibility and Low-Performance Confirmation

This is a **global rule for every Fyleon Music / Audio Studio feature**, not just the equalizer. Apply it to playback enhancements, codecs, recording modes, AI/DSP tools, spatial audio, editing operations, exporters and any optional hardware integration.

#### 6.5.1 Detect before displaying a feature

- Build a device-capability profile at app start and refresh it when the audio route, device state or relevant system capability changes.
- Check the actual Android API, codec/encoder/decoder, audio-effect, output-route, spatializer and licensed integration capabilities required by each feature.
- Check relevant resource conditions: Android low-RAM status, available memory, app memory pressure, the device's actual processing headroom for the selected task, Android media performance class where available (as a supplementary media-capability signal, not a standalone CPU score), current thermal status, battery-saver state, free storage and measured workload headroom.
- Use real capability/API results and task-specific performance measurements. Do **not** classify a phone only by its marketing name, CPU core count or advertised RAM.
- Avoid continuous benchmarking or aggressive polling. Use platform capability queries, lifecycle/memory callbacks and lightweight measurements from real operations.

#### 6.5.2 Feature visibility states

Use these states consistently:

| State | UI behaviour |
|---|---|
| **Supported** | Show the feature and enable the supported controls. |
| **Partially supported** | Show only the modes and controls that really work; hide unsupported sub-options. Explain the limitation in the compatibility details. |
| **Unsupported / unavailable** | Hide the feature or mode from its normal action surface. Do not show a dead switch or a control that cannot work. A Device Compatibility page may explain why it is unavailable. |
| **Supported, but low performance** | Keep the feature visible, label it as demanding where useful, and show the mandatory warning dialog before every new high-load operation. |
| **Temporarily unsafe** | Do not start or continue a workload that could cause instability or data loss; explain the current thermal, memory, storage or system constraint and offer a safer mode. |

Examples:

- Show Dolby Atmos only when a genuine supported and appropriately licensed/device-integrated Dolby path is detected. Keep Fyleon Spatial Sound as a separately named feature when its own processing path is supported.
- Show external-app equalizer controls only when a compatible OEM/system integration is actually available and permission/consent requirements are satisfied.
- Show only recording sample rates, bit depths, channel counts and encoders that the selected input/codec path can produce.
- Show on-device AI enhancement only when a legally usable local model/runtime is included and the device can run that processing path. Otherwise, show supported offline DSP tools without an AI label.
- If the device/audio engine cannot technically support 31-band EQ, hide that mode and show a supported alternative such as 10-band EQ. If 31-band EQ is supported but is demanding on this low-performance device, keep it available and require the Section 6.5.3 OK confirmation before enabling it.

#### 6.5.3 Mandatory low-performance warning and OK confirmation

When a device is classified as low-performance, the user must explicitly acknowledge the risk before activating an optional advanced feature or starting a resource-intensive operation. This applies even when the feature is technically supported. Use task-specific performance estimates together with memory headroom and current operating conditions; do not use media performance class as a direct CPU rating.

Suggested dialog:

> **This feature may be demanding on this device**
>
> Your phone has limited processing headroom for this operation. It may run slowly, use more battery, generate heat, or cause playback/editing delays. Your original file will remain unchanged. Continue only if you are comfortable with this.
>
> **[Cancel]  [OK, Continue]**

Rules:

- The operation must remain paused/not started until the user taps **OK, Continue**. No automatic continuation and no default-positive button.
- On a low-performance device, show the confirmation before the user first activates each optional advanced processing feature or mode (for example, enabling EQ/DSP, voice enhancement, spatial processing or a studio recording profile). Also show it before each new separate high-load job such as a large merge, multi-track mix, batch process or export. Do not repeat it for every slider movement while the same feature remains active in the same session.
- Do not add a permanent “never ask again” bypass for this safety acknowledgement.
- Apply the warning to resource-intensive modes such as high-quality multi-track mixing, large-file batch processing, high-band real-time DSP, advanced noise reduction, on-device ML enhancement, heavy spatial processing and high-bitrate/high-resolution recording or export when the device assessment indicates a real performance risk.
- Do not show this warning for ordinary play/pause/seek, browsing the library or other basic playback actions. On a device classified as low-performance, however, optional advanced features still require the explicit acknowledgement even when their expected workload is moderate.
- If the user taps **Cancel**, return to the previous screen without starting work. If the user taps **OK, Continue**, run one final safety check and then proceed using the selected mode if it remains safe.
- Where useful, explain the likely trade-off and offer a lighter preset/profile (for example Battery Saver or Balanced), but do not silently change the user's chosen quality.

#### 6.5.4 Hard safety limits still apply

The OK confirmation is permission to accept slower performance, higher battery use or extra heat; it is **not** permission to bypass hardware requirements or Android safety limits.

- If a required codec, effect, licensed integration, model/runtime or input/output capability is absent, the feature remains unavailable regardless of the user's OK tap.
- If memory is critically low, storage is insufficient, the device is in a severe thermal state, or continuing could corrupt an export/recording or destabilise playback, block or safely defer the operation and explain why.
- For an operation already running, monitor thermal and memory pressure using appropriate platform signals. If conditions worsen, offer a safe lower-cost path where possible; otherwise pause/cancel safely and preserve the original source.
- Never promise that a warning can make an unsupported feature work.

#### 6.5.5 Re-check and user experience

- Re-check capabilities when headphones/Bluetooth/USB output changes, when the user selects a different recording device, and before starting each export or resource-heavy task.
- If a feature becomes unavailable after a route/device change, stop applying that effect cleanly and explain the change without crashing playback.
- Provide a Device Compatibility page in Settings listing supported, partially supported and unavailable capabilities with concise reasons. Keep unsupported controls out of the ordinary player/editor interface.
- Store the last capability assessment only as a cache; refresh it when the OS version, audio route, app version or relevant device state changes. Do not treat a stale cached result as proof that a feature is currently available.

---

## 7. Optional Advanced Equalizer

### 7.1 User control and default state

- Equalizer is **not mandatory**.
- Default state: Off / Bypassed / Flat.
- User can enable or disable it from the player, video player or Settings.
- If disabled, audio follows the normal playback path with no unnecessary DSP processing.
- The UI must never force users through an equalizer setup wizard before playing music.

### 7.2 Equalizer controls

Provide a simple mode first and an Advanced mode for users who want fine control.

**Basic mode:**

- Master/preamp gain.
- Bass.
- Midrange.
- Treble.
- Balance (left/right), where supported.
- Reset to Original / Flat.

**Advanced mode:**

- Graphic equalizer with a practical default band count (for example 10 bands).
- Optional expanded band layout (for example 15 or 31 bands) only if the chosen DSP engine can support it accurately and performance is acceptable.
- Frequency labels in Hz/kHz.
- Per-band gain sliders.
- Parametric controls where supported: frequency, gain and Q/bandwidth.
- Preamp control.
- Output gain/volume control with safe bounds.
- Limiter/clipping indicator.

Do not promise that Android's built-in Equalizer always exposes 10, 15 or 31 bands. Its band count and ranges can be device/effect dependent. If Fyleon requires a consistent band count, use its own DSP implementation for its own playback pipeline. Show only band layouts the active engine can support; if an expanded mode is technically supported but too demanding for the current device, require the Section 6.5 warning and OK confirmation before enabling/processing with it.

### 7.3 Additional audio controls

- Bass boost.
- Treble boost.
- Voice/presence clarity.
- Stereo balance.
- Stereo width / spatial enhancement where valid.
- Compressor / dynamic range control.
- Limiter.
- Loudness normalisation (per track or replay-gain-like behaviour where metadata exists).
- Mono audio accessibility option.
- Left/right channel swap only if a real use case exists and the user intentionally enables it.
- Reverb only as an optional creative effect, not a default voice clarity enhancer.

Any control that can increase perceived loudness must be checked against clipping and hearing-safety concerns. Do not use an uncontrolled volume boost that produces distortion.

### 7.4 Built-in presets

Provide useful starting presets, such as:

- Flat / Original.
- Balanced.
- Bass Boost.
- Deep Bass (with limiter protection).
- Vocal / Voice Clarity.
- Podcast / Speech.
- Classical.
- Acoustic.
- Rock.
- Pop.
- Jazz.
- Electronic.
- Treble Detail.
- Night / Low-volume listening (gentle dynamic control; do not claim hearing protection).

Preset names describe tuning intent, not a guarantee that every headphone/speaker will sound the same.

### 7.5 User-created presets

Users can:

- Create a preset from current settings.
- Give it a custom name.
- Edit and overwrite it.
- Duplicate it.
- Delete it.
- Export/import a preset file if a safe, versioned format is defined.
- Reset an individual preset to its original values.

Presets should store values, not references to a temporary audio session. Store a schema version so future engine changes can migrate presets safely.

### 7.6 Per-device profiles

Optional profiles may be associated with output route categories:

- Phone speaker.
- Wired headphones.
- Bluetooth headphones.
- USB DAC / wired digital output.
- Car audio / Bluetooth audio.

Use reliable route information. Do not promise identification of every exact headphone model. Ask users to select a profile if Android does not expose a stable device identity.

### 7.7 Equalizer settings model (illustrative)

```json
{
  "schemaVersion": 1,
  "enabled": false,
  "presetId": "flat",
  "preampDb": 0.0,
  "bassDb": 0.0,
  "midDb": 0.0,
  "trebleDb": 0.0,
  "bands": [],
  "limiterEnabled": true,
  "outputRouteProfile": "default"
}
```

The `bands` array is populated from the selected engine's actual supported band layout. This JSON is a conceptual schema, not final production code.

---

## 8. External-App / System-Wide Equalizer Compatibility

This is a desired compatibility feature, but Android does not provide a dependable public API for an ordinary third-party app to insert arbitrary EQ processing into every other app's final output mix.

### 8.1 Support levels

Show an honest capability status in Settings:

- **Fyleon playback supported:** Fyleon can apply its own EQ to its own music/video sessions.
- **Device/OEM equalizer detected:** the device exposes a supported system/vendor audio effect or integration route.
- **External-app support unavailable:** Fyleon cannot control other apps' audio on this device.

### 8.2 Rules

- User consent is necessary for any supported external integration, but consent alone does not create an Android API that the device lacks.
- Prefer a documented OEM/system integration if one exists and is permitted.
- Do not use Accessibility Service as an audio processing mechanism.
- Do not capture another app's audio through microphone or screen recording to simulate a system-wide EQ.
- Android Audio Playback Capture is restricted by the source app's usage and capture policy; it is not a universal output-processing hook. Do not treat it as one.
- Never claim “works with every app” until it has been verified across actual supported device families.

### 8.3 User-facing wording

Suggested setting label: **Apply to other apps (device support required)**.

Suggested explanatory text: “This feature works only on phones that expose a compatible system audio effect. Fyleon always supports its own music and video playback.”

---

## 9. Dolby Atmos and Spatial Audio

### 9.1 Required direction

Include a Dolby / Spatial Audio capability module, but distinguish genuine Dolby decoding from Fyleon's own sound effects.

### 9.2 Capability path

1. Detect the device's supported audio decoders and formats.
2. Detect the Android Spatializer capability/state on supported Android versions.
3. Detect the currently connected output route and whether the selected format/output can be spatialised.
4. If a Dolby-enabled device has an approved integrated decoder, use the supported media path to pass compatible Dolby content to that decoder.
5. If a separate Dolby Audio for Applications library or SDK is required, verify licence, commercial terms, supported formats, integration requirements and product approval before implementation.
6. If Dolby is unavailable, offer Fyleon Spatial Sound / Virtual Surround as a separate, clearly labelled non-Dolby feature.

### 9.3 Dolby feature rules

- Do not display a working Dolby Atmos switch on unsupported devices.
- Do not fabricate a Dolby logo or claim Dolby certification.
- Do not label standard stereo widening, reverb or virtualisation as Dolby Atmos.
- Do not assume that every M4A/MP3/WAV file contains Atmos metadata.
- Check actual bitstream/container/codec support before exposing Atmos playback as available.
- Do not apply two competing spatialisation systems at once unless the supported device path explicitly requires it.
- Listen for route and spatializer state changes when the user connects/disconnects headphones or changes system spatial audio settings.

### 9.4 Fallback spatial sound

A separately named Fyleon Spatial Sound mode may offer:

- Gentle stereo widening.
- Headphone spatial impression.
- Channel-aware playback where source channels and device support it.
- User strength control.
- A/B comparison.

This fallback must be clearly marked as Fyleon processing, not Dolby Atmos.

---

## 10. Voice Clarity and Audio Enhancement

### 10.1 Enhancement goals

Help users improve recordings or difficult-to-hear audio using tools such as:

- Background noise reduction.
- Constant hum / hiss reduction.
- High-pass filtering for low-frequency rumble.
- Speech-focused EQ.
- De-essing for harsh “s” sounds.
- Gentle compression for inconsistent speech volume.
- Loudness normalisation.
- Clipping detection and warnings.
- Optional dereverberation where a suitable offline algorithm/model is available.
- Optional speech enhancement using a legally reusable on-device model.

### 10.2 AI and no-paid-service policy

- No paid API keys.
- No paid cloud inference.
- No server upload of voice recordings for enhancement.
- No mandatory internet connection.
- Processing should run locally on the device.
- Prefer deterministic DSP filters for the first working implementation.
- Only add an ML model after verifying the model weights' licence, commercial redistribution terms, attribution requirements, model size and performance.
- A free/open-source inference runtime does not automatically mean every model weight is free to redistribute. Review runtime and model licences separately.
- Do not call a conventional EQ/noise filter “AI”. The UI must accurately label DSP enhancement and AI enhancement separately.

### 10.3 Suggested enhancement flow

1. User selects an audio file or recording.
2. Fyleon analyses a short section locally (where practical) and offers safe suggested settings.
3. User chooses a preset: Clean Speech, Reduce Hum, Reduce Hiss, Voice Clarity, Gentle Loudness or Custom.
4. Preview original vs enhanced audio.
5. User adjusts strength and individual controls.
6. Export to a new file; never overwrite the original by default.

### 10.4 Quality safeguards

- Always provide Original / Enhanced A-B preview.
- Provide a strength slider and Reset.
- Warn if strong processing introduces metallic/robotic artefacts.
- Avoid excessive denoising that removes quiet syllables.
- Keep speech intelligibility more important than making the sound artificially loud.
- Preserve the original file and metadata.

---

## 11. Audio Editor Studio

### 11.1 Main editor

- Waveform display with zoom.
- Accurate start/end selection.
- Drag handles and numeric time entry.
- Play selection / loop selection.
- Cut, trim, split, copy, paste and delete selection.
- Undo/redo history.
- Non-destructive edit project where practical.
- Save project and reopen it later.
- Export edited audio as a new file.

### 11.2 Audio merge

- Select multiple audio files.
- Reorder clips before merging.
- Display each clip's title, duration, format and size.
- Optional gap/silence between clips.
- Optional fade-in/fade-out at clip boundaries.
- Optional per-clip volume adjustment.
- Preview the combined result before export.
- Support long merge jobs without loading every full file into RAM.
- Stream/segment processing to disk where needed.
- Show progress, estimated remaining work where reliable, cancel and retry options.
- Validate output duration, file size and decodability after export.

### 11.3 Mix and multi-track

- Multiple tracks with independent volume.
- Track mute/solo.
- Basic pan where stereo output supports it.
- Track alignment and trim.
- Optional fade envelopes.
- Mixdown to one output file.
- Show a warning if mixing would clip; provide normalisation/limiter options.

### 11.4 Other editor tools

- Noise reduction.
- Silence detection / optional silence removal.
- Fade in and fade out.
- Volume normalise.
- Compressor and limiter.
- Pitch change.
- Speed change.
- Voice effects (clearly labelled creative effects).
- Audio extraction from a local video file, subject to supported formats and permissions.
- Format conversion based on actual encoder availability.
- Batch conversion for compatible files.

### 11.5 Export formats

Offer only formats the selected encoder can really produce. Candidate formats include WAV/PCM, AAC/M4A, MP3, FLAC, Ogg/Opus and other formats only when a maintained, licence-compatible encoder is integrated. Show the selected format's expected quality/file-size implications. Do not promise unsupported encoders.

---

## 12. Professional Voice Recorder

### 12.1 Recording modes

- Standard.
- High Quality.
- Studio / Uncompressed (only when device resources and storage allow).
- Lecture.
- Interview.
- Voice Note.
- External Microphone (when detected and supported).

These are starting profiles. Users can customise the parameters and save their own recording profiles.

### 12.2 Recording controls

- Start.
- Pause and resume.
- Stop and save.
- Live recording duration.
- Input-level meter / waveform.
- Available storage warning.
- Microphone source status where available.
- Safe handling of interruption (call, audio route change, app process pressure or permission revocation).
- Auto-save / recovery strategy for interrupted sessions.
- Clear saved-file confirmation.

### 12.3 Quality controls

Expose only options supported by the current phone/recording pipeline:

- Container/format.
- Encoder/codec.
- Sample rate.
- Bit depth where the selected recording path genuinely supports it.
- Mono/stereo channels.
- Target bitrate for compressed formats.
- Microphone/source mode where supported.
- Input gain where supported by the device/path.
- Noise suppression.
- Echo cancellation where applicable.
- High-pass filter.
- Voice EQ.
- Compression.
- Limiter.
- Optional monitoring where safe and supported.

Do not promise a specific bit depth/sample rate merely because a dropdown can display it. Query actual device/codec capabilities and hide unsupported combinations. If a supported high-quality profile is likely to overload a low-performance device, show the Section 6.5 warning and require OK before recording starts.

### 12.4 Performance profiles

**Battery Saver**
- Minimal processing.
- Lower visualiser update rate.
- Avoid expensive ML inference.
- Use a supported efficient encoder.

**Balanced**
- Good speech recording.
- Moderate real-time filtering.
- Sensible CPU and battery use.

**Studio / Quality**
- Highest supported recording quality.
- Optional real-time enhancement where benchmarked.
- Larger expected file size and higher processor usage.
- Clear battery, heat and storage warning before starting when appropriate.

User can customise these settings. The app should still apply thermal/battery safety limits and never crash to maintain a selected profile.

### 12.5 Recording notification and privacy

Recording must be user-initiated and visibly active.

- Request `RECORD_AUDIO` with a clear explanation.
- On Android versions requiring it, declare and use the microphone foreground-service type and its required permissions.
- Start the microphone foreground service while the app is in a valid foreground/while-in-use state; respect current Android background-start restrictions.
- Show an ongoing notification while microphone capture continues in the background.
- Provide Pause/Resume/Stop actions from the notification where supported.
- Keep Android's microphone privacy indicator intact.
- Never hide, suppress or bypass the system microphone indicator or required foreground-service notification.
- The user may choose a privacy-preserving lock-screen notification style that shows a minimal status such as “Fyleon recording is active” without exposing the recording's filename or other sensitive details, if Android's notification visibility rules allow it. The existence of the recording must remain apparent.
- Do not offer a “secret mode”, hidden recording notification, disguised app identity or temporary setting to conceal active microphone capture.
- The recording service must stop promptly when the user stops recording, and microphone resources must be released.

This preserves transparency while allowing the user to avoid exposing unnecessary recording details on the lock screen.

### 12.6 Recordings library

- Recording name.
- Duration.
- File size.
- Format/quality summary.
- Date and time recorded.
- Date and time added to Fyleon library.
- Rename, favourite, share, edit and delete.
- Search and sort.
- Optional tags/folders.
- Local-only storage by default.

---

## 13. Audio Library Date and Time Requirements

This is a required feature, not just a cosmetic label.

### 13.1 What date is being displayed?

Use accurate labels to distinguish:

- **Added to device/media library:** Android MediaStore `DATE_ADDED`, where available.
- **Added to Fyleon:** a Fyleon-owned timestamp saved when the user imports/picks the file or when Fyleon first indexes it.
- **File modified:** Android MediaStore `DATE_MODIFIED` where available.
- **Recorded at:** timestamp captured by Fyleon when a new recording starts.
- **Last played:** Fyleon-owned timestamp updated after a meaningful playback event.

Do not call a file's modified time its creation time. Do not imply that an existing file was created today just because Fyleon discovered it today.

### 13.2 Relative labels

Group lists using the user's local calendar/time zone:

- Today
- Yesterday
- Earlier this week (optional)
- Exact date groups for older items

Examples:

- `Today · 10:13 AM`
- `Yesterday · 7:42 PM`
- `28 Nov 2026 · 11:05 AM`

The exact date format should follow the app's locale, while the detailed information view must always expose the full date and time.

### 13.3 Sorting and filtering

- Recently Added: newest timestamp first.
- Oldest Added: oldest timestamp first.
- Recently Recorded.
- Recently Played.
- Date range filter.
- Optional Today / Yesterday quick filters.

### 13.4 Persistence and correctness

- Store timestamps as epoch milliseconds in Fyleon's own database.
- Store the source of the timestamp (MediaStore, Fyleon import, Fyleon recording, unknown).
- Convert to local time only for display.
- Handle time-zone changes and daylight-saving changes correctly.
- If the timestamp is unknown, display “Date unavailable”; do not fabricate one.
- When a MediaStore row is refreshed, avoid overwriting a more accurate Fyleon import/recording timestamp with a less meaningful value.

---

## 14. Export, Open and Share Screens

### 14.1 Export-progress screen layout

Use the user's requested layout:

1. Upper large native-ad media area (prefer landscape 16:9).
2. Export title and selected output summary.
3. Main progress indicator / percentage / current processing step.
4. Lower large native-ad media area (prefer landscape 16:9).
5. Bottom anchored adaptive banner where layout permits.
6. Cancel action remains visible and separate from ads.

The progress UI must remain the visual focus. Native ads can use image or video media in the large media container. They must not overlap progress, cancel or system navigation controls.

### 14.2 Interstitial timing

Do **not** display a full-screen interstitial over a live export-progress operation. It can obscure progress, confuse users, interrupt a long-running task and make the user think the export has stopped.

Preferred flow:

`User taps Export → Export starts immediately → Progress screen with eligible native/banner slots → Export completes successfully → Natural result transition → (optional, frequency-capped interstitial) → Open / Share result screen`

Rules:

- The export must continue independently of ad loading or ad display.
- If the interstitial is unavailable, skip it immediately.
- Never make the exported file depend on the user watching or clicking an ad.
- Do not show an interstitial after every small edit/export.
- Use a frequency cap and session-level cooldown.
- Do not show an interstitial while recording, playing an important audio preview, or editing a timeline.
- The result screen must remain accessible and the file must already be safely written before a post-export ad is considered.

### 14.3 Open / Share result screen

- Keep the actual file name, size and output format visible.
- Keep Open, Share and Done actions clear and easy to tap.
- Provide one large native-ad MediaView container using a landscape/video-sized layout; the creative may contain video or image.
- Keep a bottom banner slot when enabled.
- Keep AdChoices/disclosure and ad click area separate from Open/Share actions.
- Never disguise an ad as an Open, Download or Share button.
- If no ad is available, let the result content use the available space cleanly.

---

## 15. AdMob Implementation Requirements

### 15.1 Native ad media area

- Use the official Google Mobile Ads Native Ad implementation and its NativeAdView/MediaView components.
- Request landscape media aspect ratio where appropriate.
- The aspect-ratio request is a preference, not a guarantee.
- Check the returned MediaContent to determine whether the media is video or an image.
- Use the SDK-reported media aspect ratio when laying out the content; do not stretch/crop a creative to force it into 16:9.
- Allocate a responsive large media container roughly equivalent to a landscape video tile (for example, around 16:9 width-to-height on a portrait screen), subject to the actual creative ratio and the rest of the layout.
- Support both video and image creative. Do not reject a valid image-only native ad simply because the design has a video-sized media area.
- Register all required native assets and clickable areas correctly.
- Show ad attribution/disclosure and AdChoices.
- Do not create a fake play button on image creatives.
- Do not make ad text or layout look like a native Fyleon control.

### 15.2 Banner

- Prefer anchored adaptive banner at the bottom.
- Measure available width and let the SDK calculate the appropriate size.
- Reserve space only when a banner is actually loaded/visible.
- Do not overlap player controls, export progress, buttons or Android navigation.

### 15.3 Interstitial

- Use only at a natural transition after a task has completed.
- Preload when appropriate, but show only when the user reaches the eligible transition and the ad is ready.
- If not loaded, continue directly to the result screen.
- Add a cooldown/frequency cap.
- Never block file processing, recording, playback or a critical user action.

### 15.4 Consent and network behaviour

- Follow applicable Google consent/privacy requirements for the app's distribution regions and ad setup.
- Do not request ads before the applicable consent flow is resolved where required.
- Do not retry ad loading aggressively on a failed network.
- No internet or no ad fill must never break Fyleon functionality.
- Provide an internal ad-placement enable/disable configuration for development and QA.
- Test with Google's official test ad unit IDs during development; replace with approved production IDs only at the appropriate release stage.

---

## 16. Local-First Storage and File Safety

- Music playback, equalizer, editing, recording and enhancement should work offline.
- No account is required for these local features.
- Do not upload audio recordings to a server for processing.
- Use MediaStore and Storage Access Framework in accordance with Android scoped-storage rules.
- Retain persistable URI permissions only when the user has granted them and the app needs continued access.
- Do not assume every file has a permanent raw filesystem path.
- Use streaming/buffered processing for large audio files; avoid loading an entire 78.9 MB or larger file into memory.
- Write exports to a temporary file first, validate them, then publish/rename to the final destination.
- Do not overwrite the source by default.
- Clean up incomplete temporary files after cancellation or failure.
- Show clear storage permission and destination errors.
- Keep recording and edited output local by default.

---

## 17. Performance, Battery and Thermal Design

Fyleon must offer advanced features without making normal playback heavy.

- Equalizer off by default.
- Do not instantiate optional DSP nodes until the user enables them or a preset requires them.
- Use a simple efficient path for ordinary playback.
- Use bounded buffers and streaming reads/writes.
- Keep real-time audio work off the UI thread.
- Avoid object allocation, locks and file I/O in a real-time audio callback.
- Reduce visualiser activity when the screen is off.
- Stop all unneeded audio processing when playback/recording ends.
- Monitor memory usage during large-file editing and merging.
- Use cancellable progress reporting for long conversions/merges.
- Provide Battery Saver / Balanced / Quality modes where the user benefit is meaningful.
- Do not force GPU/NPU usage; detect and benchmark supported acceleration paths.
- If the device overheats or runs low on memory, gracefully reduce optional processing or ask the user to lower the selected quality.
- Apply the global capability/visibility and low-performance confirmation rules in Section 6.5 to every feature and high-load operation.
- Detect low-RAM state, available-memory pressure, supported performance class (where available), thermal status, battery-saver state and the actual workload; do not use CPU core count or device name as the sole performance score.
- Before a high-load operation on a low-performance device, show a blocking warning dialog with **Cancel** and **OK, Continue**. The operation must not begin until OK is tapped.
- Re-check critical thermal/memory/storage safety after OK. An acknowledgement may accept slowness and extra heat, but must never override missing hardware support or a critical safety condition.
- Do not repeatedly warn during ordinary playback or light work; warn at the start of each new high-load operation when the risk applies.

---

## 18. Accessibility and User Experience

- Large touch targets for Play/Pause, 10-second seek, recording and export actions.
- TalkBack labels for all controls.
- High contrast and readable text.
- Do not communicate EQ state only through colour.
- Support system font scaling.
- Respect light/dark theme.
- Keep essential playback controls visible on smaller phones.
- Ensure banner/native ads do not obscure accessibility focus or controls.
- Allow users to disable visualisers and nonessential animation.
- Provide a clear Reset to Flat / Original control for audio effects.

---

## 19. Suggested Data Model

The final database schema must be adapted to the existing Fyleon architecture. These are conceptual fields, not a mandate to replace the current database wholesale.

### AudioItem

- `id`
- `contentUri`
- `displayName`
- `title`
- `artist`
- `album`
- `mimeType`
- `extension`
- `durationMs`
- `sizeBytes`
- `sampleRateHz` (nullable)
- `bitrateBps` (nullable)
- `channelCount` (nullable)
- `codec` (nullable)
- `artworkUri` (nullable)
- `mediaStoreDateAddedSeconds` (nullable)
- `fyleonAddedAtMillis` (nullable)
- `recordedAtMillis` (nullable)
- `fileModifiedAtMillis` (nullable)
- `lastPlayedAtMillis` (nullable)
- `timestampSource`
- `isFavourite`
- `folderLabel` (nullable)

### PlaybackState

- `currentAudioItemId`
- `positionMs`
- `playWhenReady`
- `playbackSpeed`
- `repeatMode`
- `shuffleEnabled`
- `queueItemIds`
- `activePresetId`
- `equalizerEnabled`

### AudioPreset

- `id`
- `name`
- `isBuiltIn`
- `schemaVersion`
- `preampDb`
- `bassDb`
- `midDb`
- `trebleDb`
- `bandValues`
- `compressorSettings`
- `limiterSettings`
- `spatialSettings`
- `createdAtMillis`
- `updatedAtMillis`

### RecordingSession

- `id`
- `outputUri`
- `displayName`
- `startedAtMillis`
- `finishedAtMillis`
- `durationMs`
- `sampleRateHz`
- `bitDepth` (nullable)
- `channelCount`
- `codec`
- `qualityProfileId`
- `processingSettings`
- `status` (in-progress, completed, interrupted, failed)

### ExportJob

- `id`
- `sourceItemIds`
- `operationType`
- `outputUri`
- `outputFormat`
- `progressPercent`
- `status`
- `createdAtMillis`
- `startedAtMillis`
- `completedAtMillis`
- `errorCode` (nullable)

### DeviceCapabilitySnapshot (conceptual)

- `deviceProfileId`
- `checkedAtMillis`
- `osVersion`
- `mediaPerformanceClass` (nullable; Android media capability signal only, not a standalone CPU score)
- `devicePerformanceTier` (app-assessed tier based on supported capabilities and measured workload headroom)
- `isLowRamDevice`
- `availableMemoryBytes` (snapshot only; not a permanent device property)
- `thermalStatus` (nullable)
- `batterySaverEnabled`
- `supportedCodecs`
- `supportedEncoders`
- `supportedAudioEffects`
- `supportedSpatializerModes`
- `dolbyIntegrationAvailable`
- `externalAppEqualizerAvailable`
- `capabilitySchemaVersion`

### FeatureAvailability / OperationPreflight (conceptual)

- `featureId`
- `availabilityState` (supported, partial, unsupported, low-performance, temporarily-unsafe)
- `supportedModes`
- `unavailableReason` (nullable)
- `estimatedWorkloadLevel`
- `requiresLowPerformanceConfirmation`
- `confirmationAcknowledgedForOperation`
- `preflightCheckedAtMillis`
- `safetyBlockReason` (nullable)

These are logical models only. Adapt them to the existing Fyleon data/state architecture; do not persist volatile memory/thermal values as if they were permanent device specifications. A low-performance confirmation must be tied to the specific operation and must not become a permanent “never warn again” preference.

---

## 20. Permission and Android Platform Checklist

Permissions must be requested only when the associated feature is used and must be explained clearly.

Potential permissions/capabilities to review against the current target SDK:

- Audio/media access according to the Android version and the specific media access route used.
- `RECORD_AUDIO` for microphone recording.
- Microphone foreground-service permission and manifest type as required by the target SDK.
- Notification permission where applicable to the target Android version.
- Foreground service for ongoing playback and recording, with the correct service type and lifecycle.
- Storage access through MediaStore/Storage Access Framework rather than broad storage access wherever possible.
- No Accessibility permission for equalizer functionality.
- No MediaProjection permission for attempting to create a system-wide equalizer.

Re-check all manifest and background-execution requirements at implementation time because Android requirements depend on target SDK and platform version.

---

## 21. Proposed Implementation Phases

The phases below are a suggested order. They are not permission to edit unrelated Fyleon features. Before implementation, inspect the current repository, preserve existing behaviour, and map each phase to the actual code structure.

### Phase 0 — Repository and architecture audit

- Inspect current player, file discovery, background playback, UI, ads, storage and build configuration.
- Identify the current playback engine and audio-session lifecycle.
- Record existing working behaviour and regression tests.
- Choose integration points without replacing unrelated Fyleon functionality.
- Design and implement the shared device-capability/performance assessment contract from Section 6.5 before exposing advanced feature controls.
- Define which features/modes are supported, partially supported, unsupported, low-performance or temporarily unsafe on the actual minimum/target device matrix.

### Phase 1 — Player UI and Audio Library metadata

- Apply screenshot-based layout adjustments.
- Centre the transport controls.
- Add stable file metadata display.
- Add Today / Yesterday / exact date-time grouping.
- Add original artwork and default-art fallback.

### Phase 2 — Shared playback engine foundations

- Establish the shared audio-engine interface.
- Integrate or stabilise Media3 playback/session handling where appropriate.
- Verify background playback, lock-screen controls, audio focus and video synchronisation.

### Phase 3 — Optional Equalizer and presets

- Add default-off EQ.
- Add basic and advanced controls.
- Add built-in presets and user presets.
- Add output route profiles and clipping protection.
- Test capability detection and fallback.

### Phase 4 — Audio Editor

- Add waveform, trim, cut, split and undo/redo.
- Add multi-file merge and preview.
- Add volume, fade, normalisation and conversion features.
- Add safe large-file export handling.

### Phase 5 — Voice Recorder

- Add permission education and compliant microphone foreground service.
- Add record/pause/resume/stop and notification controls.
- Add quality/performance profiles and local recordings library.
- Add robust interruption and recovery handling.

### Phase 6 — Offline voice enhancement

- Add DSP filters first.
- Benchmark speech clarity and artefacts.
- Only then evaluate a local ML model with a verified redistribution licence.
- No paid cloud/API dependency.

### Phase 7 — Spatial audio / Dolby capability

- Detect supported codecs and spatializer capabilities.
- Add device-integrated Dolby playback path where approved.
- Evaluate any Dolby SDK/licence separately.
- Keep Fyleon Spatial Sound separate from Dolby branding.

### Phase 8 — Ads and final optimisation

- Add responsive native media placements and bottom banners.
- Add post-export interstitial only at a safe natural transition and with a cooldown.
- Test image and video native creatives.
- Test no internet, no fill, consent denial and ad-load failure.
- Verify ads never disrupt playback, recording, editing or export.

### Cross-phase requirement — Capability and performance gate

- Apply Section 6.5 to every phase and every feature, not just as a final polish item.
- Do not expose feature controls until their required device capability is detected.
- Test on high-, mid- and low-performance Android devices, including low-RAM and thermally constrained cases.
- Verify that every applicable low-performance warning blocks the start until the user taps OK, Continue; Cancel must leave the operation unstarted.
- Verify that a missing hardware/API/licence capability cannot be bypassed by tapping OK.

---

## 22. Acceptance Criteria / Definition of Done

The upgrade is not complete merely because buttons or screens exist. The following behaviours must work:

### Player

- A local supported audio file plays, pauses, seeks and resumes correctly.
- 10-second back/forward controls work accurately.
- Play/Pause and seek remain responsive while ads load or fail.
- Background playback and lock-screen controls work within Android's rules.
- File title, size and duration are correct.
- Artwork appears when available; default artwork appears when missing.

### Date/time

- Newly imported/recorded audio displays Today with the correct local time.
- Yesterday items display Yesterday with the correct local time.
- Older items display an exact date and time.
- Unknown dates are not invented.
- Time-zone changes do not corrupt stored timestamps.

### Equalizer

- EQ is off/bypassed by default.
- Music playback works without opening EQ settings.
- Enabling/disabling EQ changes Fyleon playback as expected.
- Built-in presets load correctly.
- User presets survive app restarts.
- Reset returns to flat/original sound.
- Clipping is controlled when boosting frequencies.
- Unsupported Android effects fail gracefully.

### Video

- Shared audio controls affect Fyleon video audio when enabled.
- Video picture and audio remain synchronised.
- Effects do not introduce unacceptable stutter or excessive latency.

### External app support

- The app accurately identifies supported/unsupported state.
- It does not claim system-wide equalizer support on incompatible phones.
- It does not misuse microphone, accessibility or screen-capture permissions.

### Audio editing

- Trim/cut/split exports play correctly.
- Merge output preserves clip order and produces the expected duration.
- Large files are processed without loading the entire file into RAM.
- Cancelled/failed jobs do not corrupt source files.
- Original files remain unchanged unless the user explicitly chooses otherwise.

### Recorder

- Recording begins only after user action and permission.
- A visible ongoing recording notification and Android microphone indicator remain present.
- Pause/resume/stop work.
- Recording can continue after screen lock only through the permitted foreground-service flow.
- Interruptions are handled safely and temporary files are recovered or cleaned up.
- Output sample rate/bit depth/codec labels match the actual recording.

### AI / enhancement

- Basic DSP enhancement works offline.
- No paid API or cloud account is required.
- No recording is uploaded for processing.
- Any included model has a reviewed licence and documented device-size/performance test.
- Original and enhanced previews are available.

### Dolby / spatial

- Dolby controls appear only when the actual supported path is detected.
- Unsupported devices get a clear fallback, not a fake Dolby claim.
- Fyleon Spatial Sound is labelled separately.

### Device compatibility and low-performance handling

- Every capability-dependent feature is checked before its control is shown.
- Supported features/modes appear and work; unsupported features/modes are hidden from their normal action surface.
- Partially supported features show only the supported controls and clearly explain limitations in Device Compatibility details.
- Low-performance devices can still use technically supported advanced features when safe, but every applicable high-load operation shows a blocking warning first.
- The warning has Cancel and **OK, Continue** actions; processing does not start before OK is tapped.
- Cancel leaves the operation unstarted and source files unchanged.
- OK never bypasses missing codecs, effects, licences, permissions, critically low memory, insufficient storage or severe thermal safety blocks.
- Ordinary play/pause/seek and library browsing do not trigger warnings; optional advanced-feature activation on a low-performance device does.
- Capability changes (for example, output-route changes) update feature availability without crashing playback.
- Test capability and warning behaviour on high-, mid- and low-performance devices, including low-RAM and thermal-pressure cases.

### Ads

- Native media slot can show an image or a video creative without distortion.
- The ad is clearly disclosed and AdChoices is visible as required.
- No-fill and offline states collapse/fallback cleanly.
- Bottom banner does not cover controls.
- Interstitial never overlays an active export operation.
- Export is complete and saved before any post-export interstitial is shown.
- Open/Share controls cannot be confused with ad click targets.

---

## 23. Risks and Decisions to Verify Before Coding

1. **Existing Fyleon stack:** Inspect the actual repository before choosing whether Media3 can be added directly or must be integrated with the current player.
2. **Equalizer consistency:** Android's platform Equalizer effect may expose different band counts and capabilities per device. Decide whether a custom DSP path is required for a consistent UI.
3. **External-app equalizer:** Validate any OEM/system route on real phones. Do not promise universal support.
4. **Dolby:** Confirm the target decoder path, supported formats, Dolby licence/SDK requirements and approval obligations before claiming Atmos support.
5. **AI model licence:** Runtime licence and model-weight licence must both be checked. Do not bundle model weights with unclear redistribution terms.
6. **Audio codecs:** Verify decoder and encoder support on the minimum supported Android version and on real devices.
7. **Native ads:** A landscape media preference does not guarantee a video ad. Plan for image creatives and returned media ratios.
8. **Ad density:** Supporting several ad slots does not mean every slot should be shown simultaneously. Validate ad density, usability and policy compliance.
9. **Recording service:** Re-check microphone foreground-service restrictions for the final target SDK and Android versions.
10. **Large files:** Benchmark memory, CPU, thermal load and export time using files substantially larger than the screenshot's 78.9 MB example.
11. **Device capability/performance tiers:** Verify capability detection and warning thresholds on real devices; do not rely only on device names, advertised RAM or CPU core count. Tune task-specific thresholds using repeatable tests.

---

## 24. Official Technical References

Use these as implementation references and re-check the latest versions before coding:

### Android playback and audio

- [AndroidX Media3 — ExoPlayer](https://developer.android.com/media/media3/exoplayer)
- [Media3 — Background playback with MediaSessionService](https://developer.android.com/media/media3/session/background-playback)
- [ExoPlayer API — audio session ID](https://developer.android.com/reference/androidx/media3/exoplayer/ExoPlayer)
- [Android AudioEffect API](https://developer.android.com/reference/android/media/audiofx/AudioEffect)
- [Android Equalizer API](https://developer.android.com/reference/android/media/audiofx/Equalizer)
- [Android Spatializer API](https://developer.android.com/reference/android/media/Spatializer)
- [Audio playback capture restrictions](https://developer.android.com/reference/android/media/AudioPlaybackCaptureConfiguration)
- [Android high-performance audio / Oboe / AAudio](https://developer.android.com/ndk/guides/audio)
- [Android device performance class](https://developer.android.com/topic/performance/performance-class)
- [Android ActivityManager — low-RAM and memory information](https://developer.android.com/reference/android/app/ActivityManager)
- [Android PowerManager — thermal status](https://developer.android.com/reference/android/os/PowerManager)

### Android recording and media dates

- [Android MediaRecorder API](https://developer.android.com/reference/android/media/MediaRecorder)
- [Foreground-service types and microphone requirements](https://developer.android.com/develop/background-work/services/fgs/service-types)
- [Restrictions on starting foreground services from the background](https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start)
- [Android privacy checklist](https://developer.android.com/privacy-and-security/about)
- [MediaStore Audio.Media](https://developer.android.com/reference/android/provider/MediaStore.Audio.Media)
- [MediaStore DATE_ADDED timestamp semantics](https://developer.android.com/reference/android/provider/MediaStore.MediaColumns#DATE_ADDED)

### Dolby

- [Dolby: Enabling Dolby Atmos and Dolby Audio in Android mobile media apps](https://professionalsupport.dolby.com/s/article/Enabling-Dolby-Atmos-and-Dolby-Audio-in-Android-Mobile-media-apps)
- [Dolby Professional licensing](https://professional.dolby.com/licensing)

### AdMob

- [AdMob Android native ads](https://developers.google.com/admob/android/native)
- [AdMob native advanced features and media aspect ratio](https://developers.google.com/admob/android/native/options)
- [AdMob native video events and MediaContent](https://developers.google.com/admob/android/native/video-ads)
- [AdMob MediaContent API](https://developers.google.com/admob/android/reference/com/google/android/gms/ads/MediaContent)
- [AdMob Android banner ads](https://developers.google.com/admob/android/banner)
- [AdMob Android interstitial ads](https://developers.google.com/admob/android/interstitial)

### On-device AI runtime candidates

- [Google AI Edge LiteRT](https://github.com/google-ai-edge/LiteRT)
- [ONNX Runtime Mobile](https://onnxruntime.ai/docs/get-started/with-mobile.html)

An on-device runtime does not provide a blanket licence for every model that might run on it. Review each model's weights, training-data terms (where relevant), redistribution rights and commercial-use terms separately.

---

## 25. Final Product Principle

Fyleon Music must work first as a dependable local music/video player. Advanced audio processing, equalizer, spatial sound, recording and editing should enhance the experience without becoming compulsory, draining the battery unnecessarily, or interrupting normal playback.

**The central rule:** one shared, capability-aware audio architecture; show each feature only when the device can genuinely support it; keep optional effects under the user's control; require an explicit OK confirmation before high-load work on low-performance devices; use offline-first processing; keep recording transparent; be honest about Dolby/external-audio compatibility; and never let ads obstruct the work the user came to do.
