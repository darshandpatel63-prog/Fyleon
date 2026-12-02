# PC mouse and keyboard on the phone, and playing phone games with them (G56, G57)

Status: **Planned** (nothing built, nothing tested). Written 2026-10-29 from the owner's addendum in [00](00-owner-brief-round2-original.md).

## 1. What the owner wants

1. A phone or tablet is connected to a computer or laptop. The **computer's mouse and keyboard also work on the phone**, although the phone is not plugged into that mouse or keyboard.
2. The user can **play a game on the phone** using the computer's mouse and keyboard.

This is the reverse of the phone-as-controller feature in [10](10-game-controller.md). It builds on F18 and the "PC keyboard/mouse to Phone/tablet/TV" row in [../v2/08](../v2/08-input-keyboard-mouse-toolbox.md).

## 2. Two modes

| Mode | What the user does | Needs |
|---|---|---|
| **A. Phone window** (default, safest) | The phone screen is shown in a window on the computer. Mouse click = tap, drag = swipe, wheel = scroll, keyboard = typing and shortcuts, while that window has focus | Phone screen view (V2, [../v2/07](../v2/07-display-modes-desktop-mode.md)) and a phone-side control path |
| **B. Shared input (software KVM)** | The mouse moves off the computer's screen edge and continues on the phone, keyboard follows (extra E7) | Same, plus an OS permission on the computer to read input outside our window (macOS Input Monitoring, Linux Wayland portals). **Later**, Tier 2 |
| **C. Game keymap** | Keys and mouse are mapped to touch points of one game (see section 4) | Mode A plus a fast control path |

Mode A needs **no extra permission on the computer** (input is read only while our window has focus). That is why it comes first.

## 3. How the phone receives the input (honest limits)

| Phone | Path | Works for | Limits |
|---|---|---|---|
| Android, best | **User-enabled debugging helper** (wireless debugging paired once by the user) | Real multi-touch, text, keys, low delay (as scrcpy shows) | One-time setup by the user; some brands restrict it; cannot be hidden |
| Android, simple | **Accessibility service** | Taps, swipes, scroll, typing | Needs owner approval of a high-risk permission (**D-05**); blocked when Android 17 Advanced Protection is on; Play Store policy is strict; gesture-based injection is weaker for fast games (joystick and camera at once) |
| Android, view only | Screen capture only | Watching | No control |
| iPhone, iPad | **None** | Nothing | Nobody can control an iPhone from outside; we say so in the app |
| Phone with no app | Bluetooth HID from the computer | Not available on Windows and macOS | Later, Linux only, *unverified* |

The app tells the user, in plain words, which path is active and what will not work. Input delay on a local network is a design target of **under 50 ms** (unverified; to be measured on the one Android test phone).

## 4. Game keymap (G57)

| Part | Design |
|---|---|
| Profile | One per game (name, Android package id, screen size it was made for), stored on the user's devices only |
| Mapped elements | `W A S D` or arrow keys -> virtual joystick at a chosen point; mouse movement -> look/aim swipe area (relative movement); left/right click -> fire/aim buttons; any key -> tap at a point; hold or toggle; wheel -> scroll or zoom |
| Mouse capture | The mouse is locked inside the window during play; one key releases it at once |
| Editor | The computer shows the phone screen; the user drags keycap icons onto it ([03](03-ui-ux-3d-design-system.md) style); profiles can be exported and imported |
| Tuning | Sensitivity, dead zone, curve, invert, key rebinding, per-profile on/off |
| Screen | Play looking at the computer window, or looking at the phone itself (mirror off) |
| Fair play | We map input only. No auto-aim, no recoil control, no macros that play for the user, no anti-cheat bypass. Some online games forbid input tools; the user is told this when a profile is created |

## 5. Security rules (priority one, never paid)

1. **Off by default.** Needs the `Input` grant for that computer on the phone ([../v2/06](../v2/06-permissions-app-policy-access.md)); the phone's owner approves on the phone.
2. **Always visible** on the phone (status chip and notification) and on the computer while input is going across. **No stealth control.**
3. **Stop at once**: a Stop button on the phone, a notification action, and a hotkey on the computer. Revoking the grant ends input immediately.
4. Input events travel only inside the authenticated, encrypted session (`shared/crypto`), with replay checks, size limits and a **rate limit** against flooding.
5. The phone **refuses input on sensitive screens** (lock screen, system permission dialogs, uninstall and device-admin screens), best effort, so a remote peer cannot grant itself more power.
6. **No keystroke logging**: keys are read on the computer only while the mode is on, are never stored, and never written to logs.
7. Controlling someone else's device without their consent is illegal in most places; this feature works only for the user's own paired devices.

## 6. Where it fits

| Piece | Phase |
|---|---|
| Phone window, mouse and keyboard to phone (G56, mode A) | Phase 6, input and toolbox shell ([../v2/15](../v2/15-roadmap-acceptance-gates.md)) |
| Game keymap (G57) | Phase 7b, with the game controller |
| Shared input across screen edges (mode B) | Later, with extra E7 |
| Pure-logic core (event model, validation, rate limit, keymap profile checks) | A new Rust crate in `shared/input` with a Python reference model, written when its phase starts |

Plan placement (proposed, premium stays OFF): window mode with the Free keyboard and touchpad; game profiles follow the game controller row in [05](05-plans-and-feature-split.md); cross-edge KVM follows the existing KVM row. Security items are in every plan.

## 7. Open decisions for the owner

| ID | Question | Planner's proposal |
|---|---|---|
| D-38 | Which phone control path first? | The **debugging helper** for games and the main path; the **Accessibility service** only as an optional simple path, and only if the owner approves **D-05** (high-risk permission). Nothing is added to the app until the owner answers |
| D-39 | Start with window mode only? | Yes; shared-input across edges later |

Risks: **R-39** a game or a banking app may block or detect injected input, or the control path may be too slow for fast games; **R-40** a game's rules may forbid input tools. The app states both limits instead of promising "works with every game".

### Decision update (2026-10-29)

The owner answered: he does not know the technical side and asks the planner to choose what is best. **D-38 is decided by the planner:** the **debugging helper** is the main phone control path (real multi-touch, no extra high-risk app permission). The **Accessibility service is NOT added** to the plan's build list; it stays a possible later option and needs the owner's **explicit** approval of **D-05** with the risks explained, because "choose what is best" is not an approval of a high-risk permission. **D-39 (window mode first)** is accepted.

## Change log

| Date | Change |
|---|---|
| 2026-10-29 | Created from the owner's addendum (G56, G57) |
| 2026-10-29 | D-38 decided by the planner (debugging helper first, no Accessibility for now), D-39 accepted |

## Progress, 2026-11-06 (core logic built)

The pure part of G56 and G57 is built as `shared/input` (**Built-untested**): input events with a strict wire format, a rate limit against flooding, a stuck-key guard that releases everything when the session stops, and the game key map with a translator from keys and mouse movement to touch actions (tap, virtual joystick, mouse look). Safety rules 4 and 6 of section 5 are covered there (rate limit; no logging, no storage of keys). Still to build: capturing the computer's keyboard in the phone-window mode (platform), performing touches on the phone (control path, D-38), the key-map editor, the on-screen indicator and the Stop button.
