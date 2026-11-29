# ARCHITECTURE

## Folders
    lib/
      main.dart, app.dart            entry, MaterialApp, theme wiring
      core/                          config, constants, theme, storage (prefs), utils, remote settings, perf (PowerManager: battery saver, image memory)
      shared/widgets/                animations, empty state, file tiles/cards
      features/
        splash/                      animated splash
        ads/                         AdService (AdMob), banner widget
        files/
          domain/                    FileKind, FileItem, sort/filter logic (pure Dart, unit tested)
          application/               Riverpod providers (view mode, sort, filter, recents, browse)
          presentation/              home, recent view, browse view, collection view (list/grid)
        editor/                      code editor (highlighting_controller.dart, editor_screen.dart)
        preview/                     local_server.dart (127.0.0.1) + preview_screen.dart (WebView, device modes)
        files/data/file_ops.dart     create/rename/copy/move/delete + templates (pure dart:io, unit tested)
        viewer/                      one file per viewer + viewer_screen.dart (router)
                                     epub_* (parser, layout, paginator, flip_book, viewer), pptx_* (parser, viewer),
                                     office_* (docx/xlsx basic), archive, text, image, pdf
        settings/                    settings, themes, viewer toolbar settings, permissions_screen (every permission + switch)
        gpscamera/                   GPS Camera: pure rules (gps_format, gps_models, gps_policy: unit tested), gps_prefs + gps_ads (saved state), gps_services (location, address, weather, map tiles),
                                     gps_sensors (compass/level), stamp_renderer (one painter for preview AND photo), stamp_composer (decode once, crop, stamp, encode once in an isolate),
                                     gps_camera_screen, stamp_editor_sheet, gps_review_screen, gps_settings_screen, gps_banner
        music/                       Session 25: music_logic (pure: dates, grouping, sort, search, stats; tested), music_prefs (play history + tag / cover cache),
                                     music_library_screen (tabs, mini player), music_player_screen (cover tile, pinned controls, ad slots)
        recorder/                    Session 25: recorder_logic (pure: profiles, names, meter; tested), recorder_screen (Voice Recorder v1, `record` package)
        widgets/                     Session 25: widget_routes (pure: route names + widget list; tested), widgets_screen (Home widgets, Add buttons)
        legal/                       legal_links (all website pages), legal_state (agreement saved once), consent_screen (first start), legal_screen (Settings), legal_actions (open in browser)
        apps/                        installed apps (apps_model = pure filter/sort, providers, screen, guided queue screen)
        video/                       video player v1: video_player_screen (UI + gestures + queue), video_library_screen, video_settings_screen,
                                     video_models + subtitle_parser (pure, tested), video_prefs (settings + history), video_thumbs (thumbnail/info caches)
        dash/                        Fyleon Dash file sharing: dash_transport (protocol, sender, discovery, downloader; pure dart:io),
                                     dash_state (identity, save folder), dash_screens (home, send), dash_receive_screens, dash_widgets
        viewer/ (more)               viewer_prefs (toolbar settings, pure), viewer_chrome (top bar + pill widgets), file_neighbors,
                                     image_editor_screen, audio_engine (just_audio + background), media_player_screen
    config/fyleon_config.json        owner-filled config (AdMob ids, flags, remote url)
    tool/                            make_icons.py, patch_android.py
    .github/workflows/android.yml    CI

## Rules
- Features never import each other's presentation code, except through `viewer_screen.dart` and `file_actions.dart`.
- Pure logic lives in `domain/` and has unit tests (no plugins) so it can run anywhere.
- Heavy parsing (EPUB, Office, archives, directory listing) runs in isolates via `compute()`.
- Every viewer is a standalone screen taking a `FileItem`. Adding a type = new viewer + one case in `ViewerScreen`
  + one entry in `file_kind.dart`.
- State: Riverpod 2 `Notifier`s; persistence via SharedPreferences only for small settings.

## Adding later phases
- Editing: add `features/editor/` (code editor first). Viewers stay read-only.
- AI Vault: `features/ai_vault/` + secure storage adapter (Keystore/Keychain) + provider adapters.
- Backup: `features/backup/` (Google Drive appData scope, user's own account, encrypted).
- Platforms: `flutter create --platforms=ios,windows,macos,linux .` then platform CI workflows.

## Native bridge (Android)
`tool/templates/MainActivity.kt` is copied over the generated MainActivity by `tool/patch_android.py` (also committed under
android/). One MethodChannel `fyleon/native` (see `core/native/native_bridge.dart`): incoming files, storage info, APK install,
share / open with, installed apps + sizes (Usage access), app info / uninstall, clear-all-cache dialog, hotspot / Wi-Fi settings,
multicast lock. MainActivity extends `AudioServiceActivity` (needed for background audio).

## Remote changes
`core/remote/remote_settings.dart` reads a GitHub-hosted JSON (URL in config). Firebase Remote Config will
use the same `RemoteSettings` class later. Cached values are used when offline.
Example JSON:
    {"ads":{"banner":true,"interstitial":true,"rewarded":true,
            "interstitialEveryNFileCloses":4,"interstitialMinGapSeconds":180},
     "themes":{"premiumUnlockHours":24}}

## Known technical debt
- `package:flutter/material.dart` migration to `material_ui` (deprecated in Fall 2026 stable).
- Android file access is picker-based (cache copies) until SAF persistent URIs are added.

## Session 16 additions
- `core/perf/power_manager.dart`: one WidgetsBindingObserver for battery / memory rules (installed in `main()`); `motion()` + `PowerManager.lite` for animations.
- Native channel `fyleon/native` new methods: `setPip` (auto pop-up + RemoteAction buttons, events back as `pipControl`), `saveToDownloads` (MediaStore copy to
  Download/<sub>), `scanFiles`, `videoFrame` (screenshot to Pictures/Fyleon), `isPowerSave`. Media3 engine: `volume`.
- `features/preview/preview_prefs.dart`: which previewable types open as preview first; `ViewerScreen` is now a ConsumerWidget and routes them to `PreviewScreen(codeItem:)`.
- `features/video/video_tools.dart`: quick tool row model + customise sheet; A-B loop model.

## Session 18 additions: formats
- `features/formats/`: `format_catalog.dart` (catalog, pure), `magic.dart` (content detection, pure), `format_details.dart` (header facts, pure),
  `format_router.dart` (`routeByFormat()` called first in `ViewerScreen`; `viewerById()` for "Open as"), `inspector_screen.dart` (R0/R1 for every file),
  `format_scaffold.dart` (shared app bar + viewer banner + `FormatLoader` that parses in an isolate), `supported_formats_screen.dart`.
- `features/formats/parsers/*` = pure Dart parsers (csv, tree, pim, mime, geo, mesh, font, cert, doc) - all unit tested in `test/session18_test.dart`.
- `features/formats/viewers/*` = the screens. Heavy parsing always runs through `compute` (separate isolate).
- `UnsupportedViewerScreen` now only forwards to the Inspector.

## Session 19 additions: Format Packs
- `features/packs/`: `ed25519.dart` (verify only, pure), `pack_models.dart` (config, index, installed, file rules; pure),
  `pack_manager.dart` (`packsProvider`: fetch + verify list, resumable download, sha256, unzip in an isolate, install/delete,
  `loadInstalledData()` called from `main()`), `format_packs_screen.dart`.
- `config/packs.json` (asset): index address + public key. `packs/` + `tool/build_packs.py` + `build-packs.yml` / `packs-key.yml` on the repo side.
- `format_catalog.dart`: `FormatInfo.pack`, `knownViewers`, `registerExtraFormats()`, `allFormats`.



## Home-screen widgets (session 25)
`tool/templates/widgets/` (Kotlin providers, layouts, drawables, previews) -> copied into android/ by `patch_widgets()` in `tool/patch_android.py`.
Flow: widget tap -> PendingIntent with action `com.fyleon.app.OPEN_*` -> `MainActivity.handleIntent` -> `fyleonRouteForAction()` -> `pendingRoute` + `routeReady` -> Dart `home_screen._checkRoute()` -> `widgetRouteFromName()` -> the screen.
To add a widget: new class in `FyleonShortcutWidgets.kt`, action + route in `fyleonRouteForAction`, `WidgetRoute` value + `fyleonWidgets` entry in Dart, picture in `tool/make_widget_assets.py`, receiver in `widgets_receiver_xml()`, strings + info xml, test in `test/session25_test.dart`.
