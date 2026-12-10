# ROADMAP

Honest time estimates: one person + AI help. They assume weekly feedback loops through GitHub Actions.

| Phase | Goal | Estimate |
|---|---|---|
| 1 | Android MVP: open many file types, AdMob, themes, sort/filter, list/grid | 3-5 weeks (code written, needs CI fixes + device testing) |
| 1.5 | Play Store internal test, real AdMob, "Open with Fyleon", Firebase Remote Config | 1-2 weeks |
| 2 | iOS, Windows, macOS, Linux, tablet layouts (same code) | 3-6 months |
| 3 | Editing: code editor + live preview, EPUB reader with Kindle-level features, PDF tools | 4-8 months |
| 4 | Office-level editing, AI Vault, Google Drive backup, subscription | 6-12+ months |

## Product vision v2 (owner decision, Nov 2026)
Fyleon is not only a viewer. It is **a complete file manager + file creator + code workspace** for every device:
1. **File manager**: browse all folders (optional "all files access"), create/rename/copy/move/delete, search, sort, list/grid.
2. **Create anything**: text, Markdown, HTML/CSS/JS, code in any language, then PDF/DOCX/XLSX/PPTX/EPUB (later phases).
3. **Code workspace (GitHub/VS Code style)**: project folders, many files, editor with syntax colors, search/replace,
   multi-tab, git basics later; **live preview** of web projects in phone / tablet / desktop views.
4. **App projects**: write Flutter/Android/Rust/etc. code and build it in the cloud (user's own GitHub Actions); Fyleon
   cannot run those apps itself (honest limit). Web projects run in the built-in preview.
5. **Best-in-class viewers/editors per format** (Kindle for EPUB, Office for documents, Acrobat for PDF, ZArchiver for archives).
6. Free with AdMob, premium themes by rewarded ad, subscription later, AI Vault with the user's own keys, backup to the user's own Google Drive.

## Phase 1 checklist (Android)
- [x] Project structure, docs, CI workflow, icon, splash
- [x] Viewers: PDF, EPUB, text/code, image, archive listing, DOCX/XLSX/PPTX basic
- [x] List/grid, sort, filter, search, themes (free + rewarded premium)
- [x] AdMob banner/interstitial/rewarded with test ids + consent
- [ ] First green CI build (APK + AAB)
- [ ] Device testing + bug fixes
- [x] File manager basics (create/rename/copy/move/delete), code editor, web preview (code written, untested)
- [x] EPUB pages + page-flip, PPTX slide renderer (code written, untested)
- [x] Open With Fyleon intent (session 6)
- [x] Session 8: viewer toolbar, photo editor, Apps screen, background audio, Fyleon Dash (Wi-Fi/hotspot) - code written, to be compiled
- [x] Session 16: video v3 (MX tools, auto pop-up, exit interstitial, replay fix), preview-first setting, public Download copies, battery saver - code written, to be compiled
- [x] Session 17: video v3.1 (real sound effects, HW/SW decoder, double tap adds up, clock/battery, fine speed) - code written, to be compiled
- [x] Session 18: formats F0 (catalog, magic, Inspector for every file) + 18 new R2 viewers + Supported formats screen - code written, to be compiled
- [x] Session 19: Formats F1-F2 (Format Packs page, signed downloads, catalog-extra data pack, build/sign workflows) - code written
- [x] Session 20: GPS Camera (stamped photos, widget, shortcut), splash credit, website links, first-start agreement, Permissions page - code written, to be compiled
- [x] Session 21: Gallery v1 part 1 (timeline, albums, favorites/screenshots/camera/GIF chips, EXIF details, share without location) - code written, to be compiled
- [x] Session 22: Gallery part 2 = editor undo/redo, hold-to-compare, exposure/warmth/sharpen/vignette - code written, to be compiled
- [x] Session 23: Gallery part 3 (search, jump to date, albums copy/move, rename, collage, batch resize/convert, duplicates, markup, straighten/highlights/shadows/tint, slideshow, clean share) + fix of build #64 - code written, to be compiled
- [x] Session 24: Gallery finish = native + interstitial ads, Trash in viewer, date taken (EXIF), Places - code written, to be compiled
- [ ] Gallery later (only if the owner asks): MediaStore index, Set as wallpaper, Safe-folder encryption, free crop, curves
- [x] Session 25: Music v1 (library, dates, player, mini player), Voice Recorder v1, 4 home-screen widgets (Videos, Gallery, Music, Voice Recorder) - code written, to be compiled
- [x] Session 26: capability contract (M0) + equalizer in the music player (M3 first part), code written, to be compiled
- [x] Session 27: M2 first part (media-database dates, Continue bar, A-B repeat), code written, to be compiled
- [x] Session 28: M4 first part (audio editor: trim, fade, volume, save as M4A), code written, to be compiled
- [x] Session 30: M5b first part (recorder foreground service + notification + recovery), code written, to be compiled
- [x] Session 31: BIG batch (editor v2: merge / cut-out / split / WAV / extract audio; playlists; lyrics; my EQ presets; recorder space guard), code written, to be compiled
- [x] Session 32: BIG batch 2 (Albums / Artists, queue, speed + pitch, skip silence, sleep fade, M3U, rename recordings, per-output EQ), code written, to be compiled
- [x] Session 33: BIG batch 3 (voice clean-up DSP, spatial detection, post-export ad), code written, to be compiled
- [x] Session 35: BIG batch 4 (music mix, limiter + spatial, soft transitions, auto-save position, custom quality + mic choice, clean-up in Merge), code written, to be compiled
- [x] Session 36: rest of the audio plan (Opus / FLAC, spectral denoise, de-click, LUFS, ducking, sleep after N songs, widget now playing, centre ad flag), code written, to be compiled. NOT done: MP3 output (licence), real crossfade (architecture)
- [x] Session 37: CODE_STUDIO_PLAN.md, Features tab, Code Studio entry, large/video native ads, build version input - code written, to be compiled
- [x] Session 38: Code Studio CS1 (project explorer, tabs, search in project) - code written, to be compiled
- [ ] Code Studio phases CS2-CS14: see CODE_STUDIO_PLAN.md
- [ ] Music next phases (M0 capability contract, M2 engine, M3 equalizer, M4 editor, M5b recorder service, M6 enhancement, M7 spatial, M8 ads): see MUSIC_PLAN.md
- [ ] Formats F3-F6: WASM runtime + W packs (SQLite, 7z/RAR, RAW, MOBI, legacy Office, DWG...)
- [ ] Dash phase 2: Nearby Connections (Bluetooth + Wi-Fi Direct), encryption, resume
- [ ] Real AdMob ids, privacy policy, Play listing
- [ ] Play internal testing -> production

## Later ideas
Native/rewarded-interstitial/app-open ads (AdMob 6 types, carefully capped), SVG/Markdown/HTML live preview,
APK/AAB build helpers for code projects, project folders + file creation (new PDF/DOCX/EPUB/code files),
multi-key AI Vault with failover, Drive backup, subscription (in-app purchase only), tablet split view.

## Platform reality check
- iOS cannot install or run .apk/.exe; Fyleon can only list/inspect them.
- Windows builds need Windows (GitHub `windows-latest` runner); macOS/iOS need macOS runner + Apple developer account.
- Office-level editing is the hardest part; do it last.
