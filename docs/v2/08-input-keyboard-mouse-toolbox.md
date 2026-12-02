# Input, keyboard, mouse and toolbox (F13-F18, F26)

## Input anywhere (F18)

Our keyboard and mouse are **input sources** that can drive any device that allows it, not only PCs:

| Source | Target | Path |
|---|---|---|
| Phone/tablet | PC/laptop/Mac/Linux | Network session (our app on both) |
| Phone/tablet | Another phone/tablet | Network session; target control path per file 02 |
| Phone | Device **without** our app (TV, old PC) | Bluetooth HID (Android only) |
| PC keyboard/mouse | Phone/tablet/TV | Network session + target control path |
| Physical keyboard/mouse on device A | Device B | Software KVM: cursor leaves the edge of A and enters B (extra E7) |

## Full keyboard (F13)

Nothing missing. Sent as **physical key events** (scan codes) **and** as **text commits**, so typing in Gujarati, Hindi or any IME language works on the remote device.

| Block | Keys |
|---|---|
| Letters/numbers/symbols | Full layout with long-press variants |
| Modifiers | Shift, Ctrl, Alt, AltGr, Win/Cmd/Meta, Caps Lock, **sticky** (tap once) and **lock** (double tap) |
| Function row | F1-F24, Esc, PrtSc, ScrLk, Pause, Insert, Delete, Home, End, PgUp, PgDn, arrows |
| Numpad | Full, with Num Lock |
| Media/system | Volume, mute, play/pause, brightness (where the target supports) |
| Combos palette | Ctrl+C/V/X/Z/A, Alt+Tab, Win+D, Cmd+Space, Ctrl+Shift+Esc, Alt+F4 and a user-defined list |
| Secure attention | Ctrl+Alt+Del through the host service where the OS allows it |
| Layout mapping | Mac<->Windows key swap, per-host layout selection |

Behaviour: full-screen landscape, **overlay mode** (does not resize the remote), one-handed mode, translucent/resizable/movable, haptic feedback, key repeat, macros, theme and size per device, hardware keyboard passthrough.

## Mouse on the phone (F14)

Two styles, switchable from the toolbox in one tap.

### Style 1: Touchpad

- One-finger move, tap = left click, two-finger tap = right click, two-finger drag = scroll, three-finger swipes for desktop switch / task view, double-tap-drag for drag.
- **On-screen Left and Right buttons** plus a **scroll strip** (wheel) and optional middle button.
- Pointer speed, acceleration, natural scroll, tap-to-click on/off.

### Style 2: Air mouse (physical-mouse feel)

- Move the whole phone like a mouse; the pointer moves on the other device using gyroscope and accelerometer.
- **Left and right buttons** on the phone's front edge as touch zones and, if wanted, hardware volume keys; a **scroll wheel** strip between them (matches the owner's "two buttons and a wheel" description).
- Calibrate and **re-centre** with one button; sensitivity, dead zone and smoothing; "clutch" (lift the phone) by holding a button.
- Sensor data stays on the device; only pointer deltas are sent. Permission note: no special Android permission for motion sensors at normal rates.
- Rate cap and batching protect battery (file 13).

## Toolbox (F15, F26)

A side panel that is **only a thin line** until needed.

| Part | Behaviour |
|---|---|
| Handle | About 4 dp visible, larger touch area; on left, right, top or bottom |
| Open | Tap the line or swipe it inward; opens as an overlay with no layout shift |
| States | Peek (a few tools), expanded (all tools), pinned |
| Auto-hide | After a timer or on tap outside |
| Focus | Never steals keyboard focus from the remote app |
| Edge conflicts | Registers gesture-exclusion areas; user can move the handle |

### Tools (initial list; more in file 11)

| Group | Tools |
|---|---|
| Input | Keyboard, touchpad, air mouse, combos, macros, text paste-as-typing |
| View | Fit/Fill/1:1, zoom, monitor switcher, orientation lock, screenshot, full screen |
| Clipboard | Current item, history, paste-on-device, send to device |
| Files | Send file, browse, transfers |
| Media | Record screen, camera, microphone, speaker, cast, volume |
| System | Lock, sleep, restart, shutdown, wake, task list, terminal, app launcher |
| Session | Quality mode (Low/Balanced/High/Max), stats, device switcher, permissions, disconnect, panic |
| Assistant | Summon the target's assistant |
| Presentation | Laser pointer, annotate, slide next/previous, timer |

## Assistant bridge (F16)

A tool and a hotkey that triggers the target OS assistant.

| Target | Trigger (to verify per OS version in Phase 1) |
|---|---|
| Windows | The Windows assistant/Copilot key combination for that version, or an app-launch fallback |
| macOS | The Siri shortcut configured on that Mac, or the Spotlight shortcut |
| Android | Assistant key event or intent where the OS allows; otherwise open the assistant app |
| Linux | Desktop-specific launcher shortcut |
| iOS | Not available from outside |

Voice: when the owner wants to talk to the target's assistant, the controller's microphone can be routed there (needs the microphone capability on that pair). The user can also map **any physical key or mouse button** to the assistant trigger.

## Accessibility

Screen-reader labels, large touch targets, switch access, high contrast, haptics, adjustable long-press time, voice control for toolbox, full keyboard navigation on desktop.

## Acceptance

- Every key in the table reaches the target, including layout variants and IME text.
- The keyboard overlay never shifts the remote view.
- Air mouse stays usable under 100 ms input-to-pointer on LAN (design target).
- Toolbox opens and closes without losing remote focus.


## See also (Round 7, 2026-10-29)

The row "PC keyboard/mouse -> Phone/tablet/TV" is detailed in [../v3/27](../v3/27-pc-input-to-phone-and-game-keymap.md) (G56 phone window and shared input, G57 game keymap). Status: Planned.
