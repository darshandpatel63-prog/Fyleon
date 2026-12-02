# Extras added (owner said: "think and add directly")

The owner asked for extra features to be added directly. Per the process rules each extra lists its cost, risk and what it needs. Items marked **Owner gate** are not added until the owner agrees, because they touch a hard rule (store-restricted permission, stealth risk, web surface).

Priority: **P1** early, **P2** after the core, **P3** later. Effort: S/M/L. 

| ID | Extra | Why | Effort | Needs (data / permissions) |
|---|---|---|---|---|
| E1 | Wake-on-LAN and **Wake Proxy** (a always-on device in the network wakes a sleeping PC) | Remote access fails if the PC sleeps | M, P1 | Same-LAN broadcast; no data |
| E2 | Power menu: lock, sleep, restart, shutdown, with confirmation and audit | Common remote task | S, P1 | `power` capability |
| E3 | Unattended access with indicator and second factor | Needed for "from anywhere" | M, P1 | Host service; see file 06 |
| E4 | Drag and drop of files and text between devices | Natural feel | M, P2 | Uses file/clipboard grants |
| E5 | Notification mirroring and quick reply | Work on one screen | M, P2 | Android notification-listener access (Tier C, **Owner gate**) |
| E6 | Calls/SMS from PC via phone | Convenience | L, P3 | SMS/call-log are Tier C, **Owner gate**; prefer notification replies |
| E7 | Software KVM: one keyboard/mouse across devices | Core of "all devices work together" | M, P2 | Input grants |
| E8 | Extended display (tablet/TV as second monitor) | Productivity | L, P3 | Driver signing on Windows |
| E9 | Remote task manager and app launcher | Control apps | M, P2 | `system` capability |
| E10 | Remote printing | Convenience | M, P3 | Printer access |
| E11 | Find, ring and lock my device | Lost-phone safety | S, P1 | Location only if the owner asks; no tracking |
| E12 | Presentation remote (phone/watch), laser pointer, timer | Natural fit | S, P2 | Input grant |
| E13 | Media remote (volume, play/pause) | Natural fit | S, P2 | Input grant |
| E14 | Screen annotation and laser pointer in session | Teaching, support | S, P3 | None |
| E15 | Local session recording with consent | Record sessions | M, P2 | `record` capability |
| E16 | Encrypted chat, voice and video between connected devices | Talk while connected | L, P3 | Mic/camera grants |
| E17 | Send text/URL handoff ("open this link on that device") | Tiny but loved | S, P1 | Clipboard-like grant |
| E18 | **Guest sessions** (time-limited, view-only default) | Help a friend safely | M, P2 | Host approval |
| E19 | Policy presets and schedules (Work, Family, Guest, View-only) | Easy permissions | S, P1 | None |
| E20 | **Panic button**: disconnect all and rotate keys | Incident response | S, P1 | None |
| E21 | Local audit log viewer and export | Transparency | S, P1 | Local only (file 19) |
| E22 | Low-bandwidth and battery-saver modes (auto) | "No lag" | M, P1 | None |
| E23 | Low-latency **game mode** with gamepad passthrough | Gamers | L, P3 | Input grant |
| E24 | Multi-view tiles and picture-in-picture | Many devices | M, P2 | None |
| E25 | Folder sync, opt-in | Backup-style use | L, P3 | File grants |
| E26 | Cross-device search (local index, opt-in) | Find anything | L, P3 | Local index |
| E27 | Copy text from the remote screen with OCR | Handy | M, P3 | Local OCR only |
| E28 | Gujarati, Hindi and English first; right-to-left ready | Owner's users | S, P1 | None |
| E29 | Accessibility pack (screen reader, switch access, large targets) | Inclusion | M, P1 | None |
| E30 | Device status board (battery, storage, network, temperature) | Overview | S, P2 | `device-info` |
| E31 | Remote screenshot straight to the controller clipboard | Handy | S, P2 | Display + clipboard grants |
| E32 | File thumbnails and previews in the remote browser | Usability | M, P2 | Read grant |
| E33 | USB cable mode for maximum speed and stability | Fast and stable | M, P2 | USB access |
| E34 | Auto-lock host on disconnect | Safety for unattended hosts | S, P1 | None |
| E35 | **Privacy screen** (black out the host display during a session) | Hide work from onlookers | M, P3, **Owner gate** | Must be enabled by the host owner in advance, never triggered remotely without that, indicator stays on (no stealth) |
| E36 | Browser client for devices that cannot install an app | Reach smart TVs and guests | L, P3, **Owner gate** | Adds a web surface (decision D-07) |
| E37 | NFC tap to pair | Faster pairing | M, P3 | NFC |
| E38 | Security Health Center dashboard (file 12) | Makes security visible | M, P1 | Local only |

## Not added on purpose

| Idea | Reason |
|---|---|
| Hidden/stealth mode, silent remote install, auto-accept from unknown devices | Conflicts with `BLUEPRINT.md` sections 20 and 35 |
| Public connection ID that anyone can type | Main scam path of ID-based tools |
| Telemetry, analytics, advertising SDKs | Conflicts with privacy-first rules |
| Cloud storage of files, clipboard or screens | Conflicts with the no-owned-server rule |

## Added in round 2 (2026-10-18)

| ID | Extra | Where |
|---|---|---|
| E39 | Game controller (phone as gamepad, layout editor, controller-only mode) | `../v3/10-game-controller.md` |
| E40 | Nicknames, signed device profile, permission templates, select-and-disconnect | `../v3/02-connection-lifecycle-nicknames-templates.md` |
| E41 | Owner control centre (prices, switches, notifications, counters) | `../v3/09-owner-control-center.md` |
| E42 | Promo codes, staged rollouts, emergency premium pause | `../v3/09-owner-control-center.md` |
| E43 | House promotions on devices without ads | `../v3/06-ads-admob-plan.md` |

## Added in round 30 (2026-11-18)

| ID | Extra | Where |
|---|---|---|
| E44 | First real connection in the app: pairing with an invite text, a live link and ping between two devices on the same Wi-Fi; the C interface `app/ffi`; the Android permission `INTERNET` (the only permission added); `getrandom` as a direct dependency (it was already in the lock file); no new package and no new service | `../v3/35-first-real-connection.md` |
