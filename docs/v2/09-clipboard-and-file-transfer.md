# Clipboard and file transfer (F3, F17, F27)

## Clipboard (F17)

### Per-peer mode

Off, send only, receive only, both. Default is **off** until the owner grants it (`BLUEPRINT.md` Phase 9).

### Clipboard manager

| Feature | Behaviour |
|---|---|
| Current item | The last copy is always one tap away and paste-able anywhere |
| History | Default 20 items, kept for a short time. Time to live is settable (5 minutes to 24 hours, default 30 minutes) |
| Pin | Pinned items stay until removed, encrypted at rest |
| Types | Text, rich text, image, file list (large content becomes a file transfer) |
| Paste on... | Choose the **target device** for a paste, or paste from another device's clipboard |
| Per-device clipboards | Each device has its own list. The user can use a **shared** clipboard or **separate** ones, as the owner asked ("copy on one device, paste on another; separate copies for separate devices") |
| Sensitive items | Items flagged as sensitive by password managers or the OS are **never** synced and are masked in history |
| Wipe | Clear all on disconnect or revoke (option) |
| Storage | Local only. Never stored on any server |

### Platform realities

| Platform | Limit | Plan |
|---|---|---|
| Android 10+ | Background apps cannot read the clipboard | Capture when the toolbox/keyboard is in the foreground, or a one-tap "Send clipboard" button |
| iOS | Pasting shows a system confirmation; background access is blocked | Foreground only; document |
| Wayland | Clipboard access restricted | Use the portal; document compositor differences |

> **Implementation note (2026-10-18):** the clipboard rules above are implemented as pure logic in `shared/clipboard` (built, untested) and verified in the reference model. See `../v3/23-implementation-status.md`.

## File transfer (F3, F27)

### Behaviour

- Phone, tablet, laptop, PC, TV: any direction, many at once, multiple files and folders, pause/resume, cancel, queue, history (local metadata only, clearable).
- Entry points: share sheet (Android), context-menu/share (Windows), share extension (macOS), file-manager action (Linux), drag and drop between windows, toolbox, "Send to device" notification.

### Engine design

| Point | Plan |
|---|---|
| Chunking | Fixed-size chunks with a completeness bitmap for exact resume |
| Integrity | Tree hash of the file (BLAKE3-style) plus per-chunk checks; the file is "complete" only when the final hash matches |
| Partial files | Written as `name.rldpart`, renamed atomically when verified; never shown as complete earlier |
| Parallelism | Several streams, adaptive; separate path allowed (Turbo transfer, file 04) |
| Priority | Lowest class, so it never lags screen/input (file 13) |
| Encryption | Session keys plus per-transfer keys; end-to-end even through a relay |
| Large files | No in-memory loading; streaming from storage; free-space check before start |

### Receiving safely (the "all file access" question)

The owner needs wide file access and also needs hackers kept out. These rules make both true.

1. **Browse, read, write, delete** are **four separate capabilities**, each granted per peer and each revocable.
2. Remote browsing shows only folders the owner exposed, or the whole device only when the owner chose "Full access" (clearly labelled, optionally time-limited).
3. Received files go to a **Received** area first, not into system folders. Nothing is opened or run automatically.
4. Windows "Mark of the Web" and macOS quarantine flags are set on received files so the OS warns before running them.
5. Executable and script types show a warning and need a second tap.
6. File names are sanitised: path traversal (`..`), reserved names, trailing dots/spaces, hidden control characters, **right-to-left override tricks** and Unicode look-alikes are rejected or shown in escaped form.
7. Symlinks are never followed out of the shared area. Archives are never auto-extracted.
8. Limits: maximum size, file count, depth and decompression ratio; malformed manifests are rejected (fuzz-tested).
9. Delete and overwrite need explicit confirmation on the **owner's** device or a pre-granted delete capability.
10. Optional scan hook calls the OS antivirus where one exists.

### Remote storage browser

Browse, search (opt-in index), thumbnails and previews (extra E32), rename, copy, move, create folder, delete with confirmation, metadata. Android access uses the system file picker or scoped storage by default; all-files access is Tier C and needs the owner's approval (D-05).

### Speed targets (design targets, unverified until measured)

| Link | Target |
|---|---|
| Same Wi-Fi | At least 80% of measured link speed |
| USB 3 cable | Close to line rate |
| Internet direct | Close to the slower side's bandwidth |
| Relay | Bound by relay bandwidth; stated in the UI |

> **Implementation note (2026-10-18):** the "Receiving safely" rules above (names, paths, manifest limits, resume map, completion check, ratio and space limits) are implemented as pure logic in `shared/transfer` (built, untested) and verified in the reference model. See `../v3/23-implementation-status.md`.

## Acceptance (Phase 8 gate)

Corrupted, interrupted, cancelled, duplicated and unauthorized transfers are detected and handled; a partial file is never reported as complete; resume works after app kill and after network change.
