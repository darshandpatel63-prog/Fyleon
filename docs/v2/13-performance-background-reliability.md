# Performance, background operation and reliability (F9, F19, F23, F29)

## "No lag" in honest terms

Physics (network delay, encoding time, screen refresh) means **zero lag cannot be promised**. The promise is: **measured budgets, adaptive quality, and graceful degradation** (drop resolution or frame rate first, never freeze, never let a file transfer disturb the screen). Numbers below are **design targets**, not results. They become real only after measurement on real devices (`BLUEPRINT.md` section 31).

| Metric | LAN target | Internet target |
|---|---|---|
| Screen delay, capture to display (1080p) | 60-80 ms | Network round trip + about 60 ms |
| Frame rate | 60 fps when content moves | 30-60 adaptive |
| Input to visible effect | Under 50 ms extra | Network round trip + about 20 ms |
| Audio-video offset | Within 40 ms | Within 60 ms |
| Connect time | Under 2 s | Under 5 s |
| Reconnect after short loss | Under 3 s | Under 6 s |
| File transfer | At least 80% of link | Bound by the slower side |

## Stream priority classes

| Class | Traffic | Rule |
|---|---|---|
| P0 | Input, control, permission changes, disconnect | Never queued behind anything |
| P1 | Audio, microphone | Small, steady |
| P2 | Video | Adaptive; old frames are dropped, never queued up |
| P3 | Clipboard, notifications | Small bursts |
| P4 | Bulk files, folder sync | Takes only leftover bandwidth; can use a separate path |

## Techniques

| Area | Plan |
|---|---|
| Encoding | Hardware encoders where present (Android MediaCodec, NVENC/QuickSync/AMF/Media Foundation on Windows, VideoToolbox on Apple, VA-API on Linux); software fallback |
| Low delay tuning | No look-ahead, no B-frames, short key-frame interval or intra refresh, tight rate control |
| Codec ladder | H.264 as universal base; H.265/AV1 when both sides support it; high-chroma mode for sharp text |
| Dirty regions | Send only changed areas; separate cursor layer so the pointer feels instant |
| Pacing | Frame pacing, jitter buffer, drop-late policy |
| Network | Congestion control tuned for interactive video; forward error correction on lossy links; QUIC-style migration |
| Zero-copy | GPU surface to encoder without CPU copies where the OS allows |
| Multi-viewer | Encode once, send to many when settings match; simulcast layers when they differ |
| Static screens | Drop to a very low frame rate when nothing changes |
| Sensors | Air-mouse samples batched and capped to protect battery |

## Quality modes

Low, Balanced, High, Maximum (`BLUEPRINT.md` section 21) plus **Auto**, which watches RTT, loss, CPU, GPU, battery and temperature and moves between modes without asking.

## Multi-session fairness

Per-session and global budgets for CPU, GPU encoder slots, memory and bandwidth. Weighted fair scheduling so one busy session cannot starve others. Hard limits are visible in the UI ("This device can show 3 screens at once").

## Background operation per OS

See file 10 for the mechanism table. Rules:

- A persistent, honest indicator is always shown while any session, camera, microphone, recording or unattended mode is active.
- Battery-optimization exemptions are **requested politely and explained**, never forced or hidden.
- Wake locks are held only during active work.
- If the OS stops a background service, the app recovers and tells the user, instead of failing silently.

## Reliability design

| Item | Plan |
|---|---|
| Reconnect state machine | Detect loss, keep session state, retry with backoff, resume or re-authenticate |
| Crash-only mindset | Components can crash and restart without corrupting sessions or files |
| Watchdogs | Supervisor restarts helpers; a stuck stream is reset, not the whole app |
| Resource limits | Memory caps, queue caps, bounded retries |
| Safe disconnect | Clipboard, camera, mic, recording and input stop immediately; the host indicator disappears only after cleanup |
| Time | Counters for ordering; clock skew only warns |
| Stats overlay | Local-only, shows path, RTT, loss, fps, bitrate, encode time |

## Test plan (extends `BLUEPRINT.md` section 27)

| Test | Detail |
|---|---|
| Soak | 24 h and 72 h sessions with periodic input and transfers |
| Chaos | 5-20% packet loss, 200 ms delay, bandwidth caps, Wi-Fi/mobile handoff, router reboot, device sleep/wake |
| Concurrency | Scenario S1 and S6 from file 03 |
| Rendering | Rotation, zoom, notch, split-screen, keyboard overlay, toolbox, resolution changes |
| Transfer | 50 GB file, 100000 small files, kill the app mid-transfer, corrupt a chunk |
| Security | Regression map (file 12 section 10) |
| Battery/thermal | Hourly drain and temperature on reference phones |
| Real devices | Required wherever emulation cannot prove the feature; devices not yet owned are listed as a blocker, not skipped |

## Acceptance (Phase 15/17 gate)

Targets above met on the reference device set, or the shortfall is documented with the reason; no crash or data-integrity defect open; soak and chaos suites pass.


## Implementation note, 2026-11-09 (pure logic of screen sharing)

`shared/media` now holds the logic behind the "drop-late" rule and the adaptive plan: video packets of at most 1100 bytes, frames put together again with old frames and late packets dropped (never queued), a key-frame request (at most once per second) after a loss, at most 8 frames in flight and 4 MiB per frame, and a bitrate plan that goes down by a quarter at 5 % loss and up by a tenth after five good seconds, with ladders that give up resolution first (Smooth), frame rate first (Sharp) or a mix (Balanced). All numbers are design values to be tuned on real devices. Status: **Built-untested**.
