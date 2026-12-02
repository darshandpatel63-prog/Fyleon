# Locked requirements F1-F30

These come straight from the owner's brief ([00](00-owner-brief-original.md)). They are **mandatory**. Nothing here may be dropped or swapped silently; if a platform cannot support one, the plan must say so and offer options (see [16](16-decisions-risks-limits.md)).

Feasibility labels: **Full** = achievable with normal OS APIs. **Adapted** = achievable with a documented workaround. **OS-limited** = only a subset is possible; the limit is documented. 

| ID | Requirement (English) | Feasibility | Planned in |
|---|---|---|---|
| F1 | Work on all device families: Android, Windows, Linux, Apple, phones, smart TVs, laptops, computers, tablets, smart watches, other devices | Adapted (tiers) | 02 |
| F2 | Several devices, including different types, connected at the same time | Full | 03 |
| F3 | Use Wi-Fi and Bluetooth (ask the user to switch them on when needed) for high-speed data and file transfer | Adapted (OS may require a user tap) | 04, 09 |
| F4 | Full mesh: one phone linked to 3-4 laptops/computers/TV, and those also linked to each other | Full | 03 |
| F5 | Keep the existing plan; only extend it | Full | README, BLUEPRINT s40 |
| F6 | Control a home laptop/computer (with internet) from anywhere in the world, all functions and screen, from a phone or other device | Adapted (needs rendezvous/relay, see 04) | 04, 05 |
| F7 | Every device has its own QR code and link; when a connection is cut, only that device's old link/QR stops working and a new one is required | Full | 05 |
| F8 | Every device separately decides which apps are visible and controllable by others, and which are hidden | Adapted (per-app control is best-effort on some OSes) | 06 |
| F9 | The whole app runs smoothly on all devices without lag | Adapted (measurable budgets; "zero lag" is impossible) | 13 |
| F10 | Every device decides who may connect, who may not, and who to disconnect | Full | 06 |
| F11 | Two phones/tablets, or three phones plus a laptop, linked together; any device can act as the server (hub); a whole computer can open on another device in that device's view | Full / Adapted | 03, 07 |
| F12 | Two display modes: (a) **mobile view** (the phone's own screen shown on a laptop/TV), (b) **desktop mode** (the phone opens as a full desktop, like Motorola Smart Connect / Ready For), controllable by the phone **and** by keyboard, mouse and other devices | Adapted / OS-limited for phone-as-host | 07 |
| F13 | A **complete** on-screen keyboard (Shift, Ctrl, Alt, Win/Cmd, Fn row, everything) usable full-screen in landscape | Full | 08 |
| F14 | Two mouse styles on the phone: (a) **touchpad** with left and right buttons, (b) **air mouse**: move the whole phone like a mouse, with left/right buttons and a scroll wheel | Full | 08 |
| F15 | A side **toolbox** that is just a thin line when not needed and opens by tap or swipe; keyboard/mouse/tools open without leaving the remote screen | Full | 08 |
| F16 | The assistant of each device (Siri/Gemini/Copilot etc.) can be launched from our keyboard/mouse | OS-limited (per OS) | 08 |
| F17 | Clipboard: last copy kept for a while, paste anywhere; history; phone copy pastes on computer; copies stay per device and can be pasted on any other device | Adapted (Android/iOS background clipboard limits) | 09 |
| F18 | Our keyboard/mouse also work on non-PC devices (phones, tablets), even when those are connected to a PC | Adapted | 07, 08 |
| F19 | Multitasking: all connected devices can work at the same time | Full | 03, 13 |
| F20 | Device-to-device screen casting ("Miracast-like") in any direction | Adapted (own protocol; true Miracast is OS-limited) | 10 |
| F21 | A device can act as a speaker for another | Adapted | 10 |
| F22 | One device can use another's camera (e.g. computer takes a photo with the phone and saves it locally) | Full | 10 |
| F23 | Screen recording on laptop/other device; phone as microphone during calls; whole system keeps running in the background on all devices | Adapted | 10, 13 |
| F24 | Every feature of a device is usable from the devices connected to it | Adapted (permission-gated) | 06, 03 |
| F25 | After connecting, work on the local device and the remote device at the same time | Full | 03, 07 |
| F26 | The toolbox contains many tools; more tools to be thought of and added | Full | 08, 11 |
| F27 | **Security is number one**: no hacker can enter during interconnect, file transfer or connection; no data leak although all-file access exists; the app checks its own security again and again; very strong security | Defence in depth (never "unhackable") | 12 |
| F28 | No owned server: user data never goes to our server; works online **and** offline | Adapted (see rendezvous options) | 04, 12 |
| F29 | Everything works without conditions and without lag | Adapted | 13 |
| F30 | Markdown-only update of the plan; keep the old content; no zip now; remember everything | Full | this folder |

## How ambiguous wording was interpreted

| # | Owner wording | Interpretation used | Where to change it |
|---|---|---|---|
| A1 | "link" next to QR code | A one-time invite link (custom-scheme deep link) carrying the same single-use secret as the QR | 05 |
| A2 | "connection todvana aave to QR badlai jay" | On explicit disconnect, revoke or suspected compromise the pair's old QR/link/credentials die. A short network drop is a reconnect, not a disconnect (strict "rotate on any drop" is a setting) | 05, decision D-04 |
| A3 | "ek bija ne server tarike use" | Any device can take the **hub** role for a group (relay, aggregator, always-on rendezvous). It is not a cloud server | 03 |
| A4 | "miracast" | Screen casting between any two devices. Standards-based Miracast interop only where the OS exposes it; our own cast protocol is the baseline | 10 |
| A5 | "without any lag" | Measurable latency budgets, adaptive quality, graceful degradation, never silent freezing | 13 |
| A6 | "aapanu server jodata nathi" | No project-owned server stores or sees user data. A tiny stateless connection helper (self-hosted or optional) may be needed to cross NAT, and it only sees ciphertext | 04 |
| A7 | "aakhu system bg ma sharu rahe" | Required services keep running in the background, with a visible persistent indicator, within each OS's background rules | 13 |
| A8 | "all file access" | A permissioned remote file browser; it never means silent unlimited access | 06, 09 |

## Not an option (see 16 for the full list)

Hidden/stealth access, bypassing lock screens or OS permission dialogs, or any "connect by public ID" model that scammers can abuse. These conflict with `BLUEPRINT.md` sections 20 and 35.
