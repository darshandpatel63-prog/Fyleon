# Display modes and desktop mode (F11, F12, F18, F25)

## The four view modes

| Mode | What the viewer sees | Typical use |
|---|---|---|
| V1 Remote desktop | A computer's desktop on a phone/tablet/TV | Use a PC from a phone |
| V2 Mobile view (mirror) | The phone's screen (portrait) shown as a window on a laptop/TV/tablet | Show or operate the phone on a big screen |
| V3 Phone desktop mode | The phone shown as a **desktop**: apps in resizable windows on a large screen, the phone itself stays free for other use | Like Motorola Smart Connect / Ready For, but controllable by anything |
| V4 Extended display | A tablet/TV acts as an extra monitor of a computer | Extra screen |

The owner explicitly wants V2 and V3 **both**, and wants V3 to accept keyboard, mouse and other devices, not only the phone. The known weakness of vendor desktop modes (only the phone's own touch can control it) is the problem this plan fixes.

## V1 Remote desktop view (carried over from `BLUEPRINT.md` sections 10-12)

Fit, fill, 1:1, zoom, pan, full screen, monitor switch, multi-monitor, orientation change, notches and gesture areas handled, keyboard overlay that **does not resize or cover the remote desktop** (see overlay rules below), touch-to-pointer mapping stable across zoom.

## V2 Mobile view

- Phone screen captured with the system capture consent and a visible indicator.
- Shown in a window on the receiving device, with optional rotation lock and a "notch-free" mode.
- Input from the receiving device (mouse, keyboard, touch) is translated to phone gestures through the control paths listed below.

## V3 Phone desktop mode (the hard one)

Technically the phone needs a **virtual display** that hosts app windows separately from the phone's own screen.

| Tier | Mechanism | Needs | Control from keyboard/mouse |
|---|---|---|---|
| A | Mirror only | Screen capture consent | Only if a control path from file 02 is enabled |
| B | Virtual display via the **debugging helper** (user pairs wireless debugging once) | Android 11+ *unverified*; user-enabled developer options | Yes: pointer and keyboard injected through the helper, like scrcpy's virtual-display and virtual keyboard/gamepad support (verified, file 17) |
| C | Vendor modes (DeX, Ready For) | Vendor hardware | Not ours to control; we offer keyboard/mouse relay only |

What this means for the owner's wish:

- On devices where Tier B works, apps open in desktop-style windows on the big screen, and a mouse, keyboard or another phone can control them. That is the owner's target.
- Tier B needs a one-time setup by the user. It cannot be hidden or made automatic, and it can break on some phone brands. The UI must say so.
- Under Android 17 Advanced Protection the Accessibility path is blocked (file 02), so Tier B is the main future-proof path.
- Phones that allow neither Tier B nor Accessibility are **view-only** for V3, and the UI says so.

## V4 Extended display

| Host OS | Mechanism | Status |
|---|---|---|
| Windows | Indirect display driver (needs a signed driver) | OS-limited, later phase |
| macOS | Virtual display APIs (private/undocumented risk) | OS-limited, later phase |
| Linux | Virtual output / EVDI | Compositor-dependent |

## Overlay rules (F15, no overlap)

These implement `BLUEPRINT.md` section 11 for the toolbox and the keyboard.

1. The remote surface owns a fixed rectangle. Toolbox, keyboard and stats draw **above** it and never push it around.
2. The on-screen keyboard is an **overlay mode**: it does not resize the remote view, it floats; the user can move, resize, make it translucent, or dock it.
3. The toolbox handle lives in a thin edge strip, registered as a system-gesture exclusion zone so it does not collide with Android back gestures (where the OS allows).
4. No Android overlay permission is needed for in-app overlays. Drawing over **other** apps is Tier C and not planned.
5. Rotation, split-screen and picture-in-picture preserve the coordinate mapping (normalized coordinates plus per-monitor scale).

## Multi-view

A tablet, laptop or TV can show several devices in tiles or picture-in-picture, switch with one tap, and control one at a time (extra E25).

## TV experience

10-foot UI, D-pad and remote navigation, large pairing code and QR, optional "keep awake while casting", phone becomes touchpad/keyboard for the TV.

## Acceptance

- Input coordinates stay correct across rotation, zoom, monitor change and resolution change.
- The toolbox never covers the remote application unless the user opens it.
- A mouse/keyboard attached to the **viewer** can control a V3 session on supported tiers.
- Unsupported tiers show a plain explanation instead of a broken experience.
