# Game controller (G32-G36)

Turn any device into a **customizable game controller** for any other device. Examples in the owner's brief use a phone and a laptop, but the feature is for **all device pairs** (phone, tablet, laptop, desktop, TV, even a watch for a few buttons).

## 1. Modes

| Mode | What it is |
|---|---|
| **Controller-only** | The game runs and is shown on the **computer/TV**. The phone screen shows **only the controls** (joystick, buttons). No video comes back to the phone. This is the owner's "full screen on the computer, buttons on the mobile" case |
| **Controller + preview** | Same, plus a small low-latency preview on the phone (optional) |
| **Remote play** | The game runs on the host; the viewer sees the video **and** uses the on-screen controller (like normal remote control, game-tuned) |
| **Reverse** | A physical gamepad or keyboard on a computer controls a game on a phone/tablet (needs the control path on that phone, see [../v2/02](../v2/02-device-support-matrix.md)) |
| **Bluetooth gamepad** | Android phone appears as a standard Bluetooth gamepad to a TV or PC that has **no** RemoteLinkDesk app |

## 2. What the target receives

| Target | How the game "sees" our controller |
|---|---|
| Windows PC | **Virtual gamepad** (preferred) if a signed virtual-device driver is available, else **keyboard + mouse mapping** (always works). Driver availability must be verified: older community virtual-gamepad projects have changed status, so plan for our own signed driver or the mapping fallback (decision D-18) |
| Android emulators on PC (used to play mobile-style games on a computer) | **Keyboard + mouse mapping**, because those emulators map keys and mouse to touch. Joystick maps to move keys, look area maps to mouse movement, buttons map to keys or clicks |
| Linux | Virtual input device through the kernel input interface (works without a driver) |
| macOS | Keyboard and mouse mapping; virtual gamepad needs a system extension and is a later item |
| Android phone/tablet/TV | Bluetooth gamepad profile, or the control path from file 02 |
| iPhone/iPad | Not a target (cannot be controlled from outside) |

## 3. Controller design

| Element | Options |
|---|---|
| Joystick | Fixed, floating or dynamic; dead zone, curve, sensitivity, 4/8-way or analog; "run toggle" and "auto-run lock" |
| Buttons | Any number; size, shape, colour, transparency, label, haptic strength, toggle or hold, hold-time |
| Look / aim area | A touch area that acts as mouse or right stick; sensitivity, inversion |
| Triggers/bumpers | Pressure-less touch zones, with optional **hardware volume keys** as extra buttons |
| Gyro aim | Optional motion aiming (fair-play note below) |
| D-pad, ABXY, Start/Select, scroll wheel zone, quick chat keys | Ready elements |
| Multi-touch | At least 10 simultaneous touches |
| Haptics and sound | Per element |
| Themes | Same 3D "keycap" system ([03](03-ui-ux-3d-design-system.md)) |

### Layout editor

Drag, resize, rotate, duplicate, snap to grid, mirror for left-handed use, layers, undo/redo, test mode, **per-game profiles**, import/export a profile file (local, shareable by file transfer), cloud-free. Starter templates: **Battle royale** (move joystick, look area, fire buttons both sides, jump, crouch, prone, reload, weapon swap, scope, run toggle, map, inventory), **Racing**, **Platformer**, **Shooter**, **Fighting**, **Strategy/MOBA**, **Emulator keyboard-map**, **TV couch gamepad**. Templates use generic names; no game logos or trademarks in the product.

## 4. Latency and transport

Game mode is a **separate path** tuned for input:

| Item | Plan |
|---|---|
| Channel | Priority P0, **unreliable datagrams** carrying the full controller state (positions and button bits) with sequence numbers; the newest state wins; lost packets are never retransmitted for analog sticks |
| Rate | 120-250 state updates per second while touched, idle heartbeat otherwise |
| Target | Under 20 ms extra on LAN (design target, unverified until measured) |
| Isolation | Game mode pauses file sync, big transfers and heavy effects; ads are off ([06](06-ads-admob-plan.md)) |
| Wireless | Same-Wi-Fi 5 GHz or USB tethering recommended; shows a "network quality for gaming" meter |
| Battery | Screen dims but stays on; haptics tuned; thermal guard |

## 5. Permissions and safety

- Needs the **gamepad/input** capability for that pair (granted per device and per template).
- A clear on-screen indicator on the host while a controller is connected, and one-tap disconnect on both sides.
- Controller input cannot reach anything outside the **chosen target app or window** if the owner turns on "game focus lock" (input is dropped when another window is in front).
- No key combination that can run system commands is sent from game layouts unless the owner adds it.

## 6. Fair play and rules (important)

Many online games ban cheating and some detect virtual input devices or emulators.

- The app **does not include**: auto-fire/turbo, recoil compensation, aim assist, macros that perform several game actions per press, memory reading or any game-specific hack.
- Gyro aiming is the player's own motion, like a console gamepad.
- The app tells users: "Some games forbid emulators, virtual controllers or third-party input. Check each game's rules. You are responsible for compliance."
- Anti-cheat may block virtual input; this is outside our control and not a defect we can promise to fix.
- The product does not market itself for any specific commercial game and does not ship any game's assets.

## 7. Plans

See [05](05-plans-and-feature-split.md): Free gets one layout and two profiles; higher plans add profiles, gyro, sharing, TV templates.

## 8. Phase and acceptance

Planned as **Phase 7b** after input and local transport ([16](16-roadmap-decisions-risks.md)). Acceptance: layout survives rotation, multi-touch works with 10 fingers, state packets stay in order, loss of packets never sticks a key down (a **dead-man release** drops all buttons if the heartbeat stops for 300 ms), permission revoke stops input in about one second, mapping fallback works on a Windows PC and an Android emulator target.


## Round 7 note (2026-10-29)

The **Reverse** mode now has its own plan: playing a phone game with the computer's mouse and keyboard (key-to-touch mapping, mouse look, per-game profiles). See [27](27-pc-input-to-phone-and-game-keymap.md) (G57). Status: Planned.
