# FEATURES

Legend: [x] done in code (untested on device) | [ ] planned

## Phase 1 - Viewing
- [x] PDF (pdfrx: zoom, text selection)
- [x] EPUB basic: chapter per page, TOC, text size, line spacing, paper/sepia/night
- [x] Text + code with syntax highlighting (30+ languages), font size, word wrap
- [x] Images with pinch zoom (JPG, PNG, GIF, WEBP, BMP)
- [x] Archive listing: ZIP, JAR, WAR, AAR, APK, AAB, IPA, TAR, TGZ
- [x] DOCX, XLSX, PPTX basic text/table preview
- [ ] Open With Fyleon from other apps
- [ ] Markdown/HTML/SVG rendered preview (Phase 3 live preview)

## Phase 1 - App
- [x] List view and grid view, animated
- [x] Sort: last opened, name A-Z, Z-A, recently modified, oldest, recently added, size (both), type
- [x] Filter chips: All, PDF, Docs, Books, Code, Images, Archives, Other; search by name
- [x] Themes: Auto, Fyleon Light, Fyleon Dark, AMOLED (free); Ocean, Emerald Forest, Sunset, Royal Purple, Rose Gold, Neon Cyber (rewarded ad)
- [x] AdMob banner, interstitial (after closing a file), rewarded (premium themes)
- [x] Splash, smooth transitions
- [ ] Browse device folders (needs all-files access decision)

## Added in session 4 (code written, awaiting first device test)
- [x] Optional all-files access, real file manager: browse every folder, new folder/file/web project, rename, copy, cut/move, paste, delete, details
- [x] Code editor: syntax colors while typing, line numbers, undo/redo, save, symbol bar, auto indent
- [x] Web preview (HTML, SVG, Markdown) in Phone / Tablet / Desktop views, relative CSS/JS/images, unsaved text
- [x] EPUB: real pages that fit the screen, page-turn flip animation, tap/drag, page slider
- [x] PowerPoint: slide rendering with positions, fills, text, bullets, pictures, tables
- [ ] Next: multi-file project view with tabs, search/replace, console panel in preview, Markdown/HTML split view,
      create PDF/DOCX/XLSX/PPTX/EPUB files, Open With Fyleon, text selection in the EPUB reader

## Session 6 (code written, awaiting device test)
- [x] Google-Files-style home: recent, categories with sizes, collections, storage with free space
- [x] Trash with restore/undo/auto-purge, Starred, Favorites, Safe folder (PIN)
- [x] Audio and video player (MP3, M4A, FLAC, WAV, MP4, MKV, WEBM...)
- [x] Fyleon appears in Open with / Share / Send to (any file type)
- [ ] Installed apps list, biometric unlock for Safe folder, encryption of the Safe folder, Save to / Download in
- [ ] Create new PDF/DOCX/XLSX/PPTX/EPUB files + their editors (next big block)

## Session 7 (code written, awaiting device test)
- [x] Open by content (extension-less files), archives with folders + open/extract, APK install screen, three-dots menus
- [x] Native ads between files, editor: find/replace, comment toggle, suggestions, color swatches, problems panel
- [x] Sample files generator, floating dock + responsive rail, storage ring hero, new transitions
- [ ] Git (clone/commit/push), multi-file tabs, terminal, installed-apps list, multi-select, compress to ZIP, create PDF/DOCX/XLSX/PPTX/EPUB

## Session 8 (code written, awaiting first compile + device test)
- [x] Dock + banner above the Android navigation buttons; Recent "See all"
- [x] Image viewer: swipe to neighbouring pictures, zoom, hide bars, photo editor (crop, rotate, flip, filters, adjust)
- [x] Viewer toolbar customisable in Settings (star, heart, share, edit, details, open with, previous/next: top bar / menu / pill / hidden)
- [x] PDF and PowerPoint: all pages in one scroll with "3/52" page pill
- [x] Apps screen: installed / system / APK files, large / unused / games, sizes, cache sizes, guided cache clearing, uninstall, APK backup/share
- [x] Background audio + video sound (notification controls), "Audio only" mode for videos, Settings switch
- [x] Fyleon Dash: send/receive over Wi-Fi or hotspot, QR code, 5-7 digit code, nearby list, many receivers, progress, ads between files
- [ ] Dash: Bluetooth / Wi-Fi Direct (Nearby Connections), encryption, resume, desktop tests
- [ ] Viewer toolbar in EPUB/archive viewers, image lens/OCR, free-hand crop, multi-select picker in Dash

## Session 11: Video player v1 (code written, awaiting first compile + device test)
- [x] Own player screen: gestures (seek, brightness, volume, pinch zoom, double-tap skip, hold 2x), aspect modes, lock, rotate, speed, repeat, shuffle, folder queue, resume
- [x] Subtitles SRT / VTT / ASS-SSA: auto sidecar, choose file, delay, size, colour, outline, background; remembered per video
- [x] Video library: All / Folders / Recent / Favorites, search, sort, list/grid, thumbnails + duration, watched progress, multi-select actions
- [x] Details sheet (container, tracks), playlist sheet, honest unsupported-codec screen, Settings > Media > Video player
- [x] Session 12: decoder check banners, stall watchdog, playback log, sleep timer, frame step, library thumbnails made safe (one at a time, never during playback, switchable)
- [ ] v2 (needs a stronger engine): audio-track + embedded-subtitle selection, Picture-in-Picture, frame-step, chapters, software decoders, network streams, trim/convert tools

## Session 15: Video v2 (code written, awaiting first compile + device test) - see VIDEO_V2_PLAN.md
- [x] Quality engine (Media3, native picture surface) with automatic fallback to the standard player
- [x] Sound & picture sheet: audio / picture stream choice, picture size limit, picture enhancement presets + sliders, Smart sound, volume boost, equalizer, bass, surround, skip silence
- [x] Subtitles inside the video, Picture in picture, HDR + decoder size (4K / 6K / 8K) information
- [x] Playback log and status line removed
- [ ] v2.1: sharpen / denoise, FFmpeg decoders, picture subtitles, audio delay, chapters; v3: network streams, casting, trim tools

## Session 16: Video v3 + preview first + battery (code written, awaiting compile + device test) - see VIDEO_V3_PLAN.md
- Replay button bug fixed (seeking back after the end now removes it; never two centre buttons)
- MX-style quick tools row + Customise tools: mute, A-B repeat, night mode, mirror, vertical flip, screenshot (Pictures/Fyleon), speed sheet,
  background play, rotate, sleep, pop-up, shuffle, loop, playlist, equalizer
- Pop-up window on Home (auto picture-in-picture in the video's own shape) with previous / play-pause / next buttons
- Interstitial after leaving the player (capped, remote keys) - MONETIZATION.md
- Settings > "Open as preview": HTML / SVG / Markdown open as the preview first (per type + "all" switch), with a Code button on the preview
- Files shared TO Fyleon ("Share" / "Send to") and files received with Dash are kept in the phone's Download/Fyleon (Shared) folder (MediaStore)
- Battery saver (Auto / On / Off), smaller image memory, no polling thumbnails, no thumbnail work in the background

## Session 17: Video v3.1 (code written, awaiting compile + device test) - VIDEO_V3_PLAN.md section 11
- Equalizer / bass / surround / volume boost now REALLY work (were UI only): quality engine + audio-only mode; permission added
- HW / SW decoder chip + default decoder setting, real decoder names in Video details
- Double tap adds up (+10/+20/+30 s), clock + battery in the player, fine speed slider (0.05 steps), custom sleep timer
- Build workflow: APK only in a GitHub release (no Actions artifacts)

## Session 18: Formats (code written, awaiting compile + device test) - FORMATS_BLUEPRINT.md "STATUS"
- Inspector for EVERY file: real type by content, what Fyleon can do (R1/R2/R3), header facts (EXE/DLL, ELF/.so, Java class, SQLite, WASM,
  Safetensors, GGUF, torrent), MD5/SHA-1/SHA-256, hex, text strings, Open as (Text / Picture / Archive / Audio-video / detected type), Open with another app
- New readers: CSV/TSV (sort, search), JSON/XML tree (search, open/close all, Text/edit), ODT/ODS/ODP, RTF, FB2 (cover, chapters), Jupyter,
  contacts (.vcf, photos), calendar (.ics), mail (.eml/.mbox/.mht: safe HTML, attachments open/save), GPX/KML/TCX/GeoJSON (track drawing,
  distance, time, climb), STL/OBJ 3D (turn, zoom, wireframe), fonts (try any text), certificates (validity, fingerprints, SAN; keys never shown),
  subtitle list, CBZ/CBT comics, TIFF/TGA/PSD/PNM/EXR/DDS pictures, HEIC/AVIF
- Settings > Supported formats (597 extensions, search by .ext)
- Viewer banner (remote `ads.viewerBanner`) on list/table viewers only

## Session 19: Format Packs (code written) - FORMATS_BLUEPRINT.md "STATUS (session 19)"
- Settings > Format Packs: search, filters, categories, storage, Wi-Fi only, Get / Update / Delete / Pause-resume, signed + checked downloads
- First pack "More file types (catalog)": ~100 extra text / config / template / diagram extensions + glTF as a tree
- Inspector: "Format Packs" button for formats with a planned pack

## Ideas taken from other file managers
(From general knowledge of Google Files, Xiaomi/MIUI, Samsung My Files, Oppo/Realme (ColorOS), iOS Files, Windows Explorer,
macOS Finder, Linux file managers. Own UI and names; nothing copied.)
| Seen in | Idea | Status in Fyleon |
|---|---|---|
| Google Files | Recent "See all", Apps screen with Large/Unused/Games, quick image actions, swipe between pictures | done (session 8) |
| Google / Samsung | Quick Share style nearby sending | done as Fyleon Dash (Wi-Fi/hotspot), Nearby later |
| Xiaomi, Oppo, Realme | Cleaner (cache, junk, large files), app manager | cache sizes + guided clear done; large-file/duplicate cleaner planned |
| Samsung My Files | Storage analysis, APK backup of installed apps | APK backup done; storage analysis planned |
| Windows Explorer | Quick access / pinned folders, tabs, dual pane, details pane | pinned folders + tabs/dual pane planned (tablet/desktop) |
| macOS Finder | Colour tags, Quick Look preview, column view | tags + long-press preview planned |
| iOS Files | Recents/Shared/Tags, "On My iPhone" structure | Recent tab exists; tags planned |
| Linux (Nautilus, Dolphin) | Bookmarks sidebar, split view, bulk rename | planned (bulk rename, split view) |

## Benchmarks to beat (later phases)
- EPUB: Kindle - highlights, notes, bookmarks, dictionary/translate, X-ray style info, fonts, themes, brightness, reading progress/stats, cloud-free sync through the user's Drive.
- Office: Microsoft Word/Excel/PowerPoint - full layout, styles, tables, charts, tracked changes, formulas, slide show; plus extras (AI assist via AI Vault).
- PDF: Acrobat/Xodo - annotate, sign, fill forms, merge/split, OCR.
- Code: VS Code/Acode - editor, tabs, search/replace, git basics, live preview, project templates, build helpers.
- Archives: ZArchiver - extract, create, password ZIP.
- Create new files: PDF, DOCX, XLSX, PPTX, EPUB, code projects (HTML/JS/Dart/Flutter/Rust/Java...) from templates.

## Honest limits
- iOS cannot run APK/EXE. Building apps on-device (APK/AAB/EXE) is not realistic on phones; code projects can be written, previewed and exported, and built with GitHub Actions.
- Full Office parity is a multi-year effort; we ship in steps.

## Added in session 20 (code written, awaiting first build + device test)
- [x] GPS Camera (Files > Categories, right of Apps; widget; long-press shortcut): live preview, tap focus, pinch zoom, exposure, AE/AF lock, flash/torch, timer, grid, level, 4:3 / 16:9 / Full
- [x] Photo stamp: place, region, address, latitude/longitude (decimal or DMS), Plus Code, date, time, time zone, accuracy, altitude, compass, optional weather, note, captured by, flag, map with pin + attribution
- [x] Stamp designer: show/hide + reorder every field, colours, see-through, radius, border, shadow, sizes, spacing, map side/size, drag + resize on the live preview, presets, saved templates, reset
- [x] Quality Maximum / High / Balanced, one decode + one encode, clean original (optional), hidden EXIF GPS (separate switch), gallery album "Fyleon GPS Camera"
- [x] Honest location states: getting location, last known (age), manual location, no location, simulated, low accuracy
- [x] Fyleon logo on the stamp; one rewarded ad removes it for 1 hour
- [x] Splash credit "Powered by DD Tech Labs Hub"
- [x] Settings > Legal & support: all pages of the Fyleon website (terms, privacy, disclaimer, permissions, data safety, advertising, children's privacy, DMCA, security, refunds, cookies, FAQ, contact, product page, company page)
- [x] First start only: agree to Terms / Privacy / Disclaimer
- [x] Settings > Permissions: every permission, why, and an on/off switch
- [ ] GPS Camera: HDR / night mode, true-north compass, iOS + desktop



## Gallery (session 21, code written, not yet device-tested)
- Files > Images opens the Gallery: timeline grouped by day / month / year, chips All / Albums / Favorites / Screenshots / Camera / GIFs, 2-6 pictures per row.
- Albums = device folders (Camera first). Multi-select: favorite, share, share without location (clean JPEG copy), Dash, Trash.
- Picture viewer: swipes in gallery order; Details sheet with camera, lens, settings, date taken, size and location (EXIF, JPEG).
- Planned (part 2): editor undo/redo + before/after, exposure/warmth, MediaStore index, add to album, markup, duplicates, map view.

### Photo editor (session 22)
- Undo / Redo / Reset all, hold-to-compare with the original, discard prompt.
- Tools: Crop, Rotate/Flip, Filters, Light (exposure, brightness, contrast), Color (color, warmth), Detail (sharpen, vignette). Save as copy or replace.

### Gallery part 3 (session 23)
- Search, Jump to date, View menu, auto refresh, Recently deleted, Find duplicates.
- Selection: copy / move to album (new album too), rename pattern, collage (2-9), resize / convert / watermark, Safe folder.
- Viewer: Markup (pen, highlighter, arrow, box, circle, text, solid redact), Share without location, Slideshow.
- Editor: Straighten, Highlights, Shadows, Tint.

### Gallery finish (session 24)
- Native ads between photo blocks and in Albums / Places, interstitial after closing the viewer (normal rule), banner at the bottom.
- Viewer: Move to Trash (top bar + bottom button).
- View menu: Use date taken (EXIF). Chip: Places (grouped by GPS, place names from the phone's geocoder).


## Music, Voice Recorder and home-screen widgets (session 25, code written, not yet device-tested)
- Files > Audio opens the Music library: tabs All / Folders / Recent / Favorites, search, 8 sort options, groups Today / Yesterday / exact date with the time ("Date unavailable" is never invented), multi-select (favorite, share, Trash), mini player, banner + small native ads.
- Music player: cover art (own cover or Fyleon default art, never blank), centred [10 s back] [Play/Pause] [10 s forward], speed, shuffle / previous / next / repeat, sleep timer, details sheet (tags, bitrate, sample rate, codec, dates and where each date comes from), queue = songs of the folder. Keeps playing after the screen is closed.
- Voice Recorder v1: record / pause / resume / stop / discard, level meter, 4 quality profiles (only what the phone supports), recordings list with the real recording time, saved in Recordings/Fyleon. Pauses when the app is left (service + notification later).
- Home widgets (Android): Videos, Gallery, Music, Voice Recorder, plus the GPS Camera widget. Each shows the Fyleon logo; one tap opens that feature directly. Files > Home widgets has an Add button for each.
- Planned (see MUSIC_PLAN.md): equalizer + presets, audio editor (trim / merge / mix / convert), recorder service, offline voice enhancement, spatial sound, export screens with ads.

- Equalizer (session 26, music player): off by default, 8 presets, per-band sliders, volume boost up to +6 dB, uses the phone's own equalizer; one-time notice on slower phones. Not in the video player yet.
- Music (session 27): real "added" date from the Android media database, "Continue" bar after a restart, A-B repeat in the player.
- Audio editor (session 28): waveform, trim, preview, fade in / out, volume / normalise, save as a new M4A with progress and Cancel; the original is never changed. Merge, mix and other formats come later.
- Voice recorder (session 30): keeps recording with the screen off or the app in the background, with a notification (Pause / Resume / Stop); interrupted recordings can be recovered.
- Session 31: Audio editor v2 (Keep / Cut it out / Split, Merge songs, extract audio from a video, M4A or WAV), Playlists, Lyrics from .lrc files, my own equalizer presets, recorder free-space guard.
- Session 32: Albums and Artists browsing, queue sheet, speed + pitch, skip silence, sleep timer with fade (keeps running after closing the player), M3U playlist share / import, rename / edit / share recordings, separate equalizer settings for speaker / wired / Bluetooth.
- Session 33: Voice clean-up in the audio editor (rumble, hum, hiss, speech boost, even loudness, with a 15-second listen-first button), honest spatial-sound check on the Device compatibility page, ad after saved edits (every 2nd result, cooldown).
- Session 35: background music under a recording, limiter + spatial sound, soft fade between songs, position saved while the screen is closed, custom recording quality + microphone choice, voice clean-up in Merge.
- Session 36: save as Opus or FLAC, spectral noise reduction, click removal, loudness target (-16 / -14 / -23 LUFS), music ducking, sleep timer after 2 / 3 / 5 songs, song title on the Music widget, optional centre-tile ad.
