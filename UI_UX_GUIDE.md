# UI / UX GUIDE

## Principles
- Open a file in one tap. Ads never stand in the way.
- Calm, modern, rounded (Material 3), generous spacing, color by file type.
- Motion is short and meaningful: 220-320 ms, ease-out curves.

## Design tokens
- Radius: cards 18, tiles 14, chips pill, dialogs 28 (Material default).
- Brand gradient: #4F46E5 -> #7C3AED -> #06B6D4 (indigo, violet, cyan).
- File type colors: see `FileKind.color` in `features/files/domain/file_kind.dart`.
- Typography: Material 3 defaults (system font). No runtime font downloads.

## Patterns
- Files tab: filter chips on top, list or grid below, "Open file" extended FAB.
- Sort via bottom sheet (current option highlighted with a check).
- List items fade+slide in (staggered, max 8 steps). Grid cards show image thumbnails for images.
- Viewers: own AppBar, minimal chrome; reader screens (EPUB) use reading themes independent of the app theme.
- Empty states: icon + one sentence + one action.
- Settings: grouped sections with uppercase labels; "Coming soon" items show a snackbar.

## Session 8 patterns
- Bottom bars (dock, banner, selection bars) always sit inside `SafeArea(top:false)` so Android navigation buttons never cover them.
- Viewers: overlay top bar (gradient) + optional floating pill; owner-configurable (Settings > Viewer toolbar). One tap hides the bars.
- Paged documents (PDF, PowerPoint): one continuous scroll + "3/52" pill with up/down buttons (tap the number to jump).
- Apps screen: pill tabs, filter chips, long-press = multi-select with a bottom summary (cache + size) and actions.
- Dash: animated radar rings while searching, gradient Send / Receive cards, QR + big spaced code on the sender, avatars for devices.

## Layout rule that cost us a black screen
Never use a plain `Stack` for a full-screen layer: it shrinks to its non-positioned children and a single `SizedBox.shrink()` makes it 0 x 0 (nothing visible, nothing touchable).
Use `FullScreenStack` (shared/widgets/full_screen_stack.dart) or give the Stack only `Positioned` children.

## Accessibility
Tooltips on icon buttons, text scaling respected, contrast from Material color schemes. Review before release.

## Session 20 additions
- First start: one agreement screen (Terms / Privacy / Disclaimer, tap to read, checkbox, "Agree and continue"). Never shown again.
- GPS Camera: black full-screen camera; top row = flash, timer, shape, grid, level, settings; location chip top-left of the picture (tap = location options); tap the stamp = open the stamp designer (bottom sheet, live preview stays above);
  bottom = thumbnail, shutter, switch camera. The banner sits below the controls, never over the picture.
- Permissions page: one switch per permission with a one-line reason; honest note that Android has the last word.


## Session 25 additions
- Music player: toolbar (back, title, favorite, share, details, more) - optional large native ad - centre cover tile (28 px radius, 62 % of the width, max 320) - title / artist / facts - optional second large ad - PINNED: seek bar, centred row [10 s back] [Play/Pause 52 px, filled] [10 s forward], then shuffle / previous / speed chip / next / repeat - banner. Only the middle part scrolls, so no ad can cover a control.
- Music library rows: 46 px cover tile, title, artist + length + size, and the time ("Today · 10:13 AM"); group headers in the primary colour with a count; mini player (secondary container) above the banner.
- Voice Recorder: big timer (red while recording), level meter of the last 48 readings, one 88 px round button (red mic = start / resume, primary = pause), Stop and Discard beside it, quality chips with a plain summary line ("AAC · 96 kbps · 44.1 kHz · mono") and the size per minute.
- Widgets: rounded 22 dp gradient card (video orange, gallery pink-violet, music violet-indigo, recorder red-rose), the symbol with the Fyleon logo inside it, wide layout adds the name.

- Audio editor: file name + size / length, waveform (110 px, selected part in the primary colour), range slider, Start / Length / End line, Preview button, Fade in / Fade out / Volume sliders (+ Normalise), quality chips, full-width Save; saving shows a progress bar with Cancel; result screen with a check mark, Play / Share, Edit again / Close and one large native ad.

- Session 31: library tabs All / Folders / Recent / Favorites / Playlists; selection bar: favorite, add to playlist, merge (2+), share, trash; AppBar Tools menu; player chips row: A, B, Lyrics, A-B label; editor: mode selector (Keep it / Cut it out / Split) under the preview, Format chips (M4A / WAV); merge screen: draggable song list with numbers, gap chips, fades, volume, format.

- Session 32: library tab 'Browse' = segmented Folders / Albums / Artists with a small progress line while tags are read; player chips row wraps (A, B, Lyrics, Queue + A-B label); More menu: sleep timer, Edit audio, Add to playlist, Speed and pitch, Skip silence; recordings have a three-dots menu.

- Session 33: editor card 'Voice clean-up' (preset chips, hum chips, 'Hear 15 seconds with clean-up', plain honest note); Device compatibility shows a detail line under 'Spatial sound'.
