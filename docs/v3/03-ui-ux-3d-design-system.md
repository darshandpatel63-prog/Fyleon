# UI/UX and 3D design system (G9)

Goal: the best-looking and best-feeling remote-control app, with **raised 3D buttons**, an original menu, rich animation and themes, **without ever hurting the remote session**. The look must be original (no clone of AnyDesk, TeamViewer, Phone Link, DeX, Smart Connect). Design DNA is frozen at Phase 4 and checked with a distinctness test (process rule).

## 1. Design principles

| Principle | Meaning |
|---|---|
| Tactile | Everything pressable looks like a physical key or switch that sinks when pressed |
| Depth with purpose | Depth shows hierarchy: closest is most important or most dangerous |
| Calm during sessions | Heavy effects stop on the remote view surface; chrome fades to a thin line |
| Fast | 60 fps minimum, 120 where the screen allows; effects degrade before frame rate does |
| Honest | Colour, icon and text always agree; danger is red and says what will happen |
| Accessible | Contrast, large targets, reduce-motion, haptics, screen reader |

## 2. 3D button system ("Keycap")

Flutter drawing only (no 3D engine): layered shapes, gradients, shadows and small transforms.

| Layer | Purpose |
|---|---|
| Base plate | Dark rim and drop shadow, gives height |
| Side wall | A few pixels of darker colour under the face, shows thickness |
| Face | Gradient plus top-edge highlight and a faint inner shadow |
| Gloss | Soft specular streak that moves slightly with the phone's tilt (gyro, optional) |
| Glow | Optional coloured light under the key for active states |

| State | Look and feel |
|---|---|
| Rest | Raised; shadow offset 6 px |
| Hover/focus (desktop, TV) | Lifts 2 px, glow ring |
| Pressed | Sinks 4 px, shadow shrinks, **haptic tick**, optional soft click sound |
| Toggled on | Stays slightly down and lit |
| Disabled | Flat, desaturated, no highlight |
| Danger (Disconnect, Delete, Panic) | Red keycap with a **hold-to-confirm ring** when the action cannot be undone |

Button families: **Keycap** (primary), **Pill switch** (toggles), **Dial** (sliders and quality), **Joystick cap** (game controller, mouse wheel), **Tile** (devices and plans), **Chip** (state).

## 3. Original menu: "Orbit Dial" plus "Dock rail"

| Piece | Behaviour |
|---|---|
| Orbit Dial | Thumb-reachable fan of raised keys opening from a corner of the screen (left or right, remembered); long-press a key for its sub-menu; spins gently on open |
| Dock rail | Bottom or side rail of raised keys on tablets, laptops and TVs |
| Toolbox line | In sessions the toolbox is only a thin glowing line (see [../v2/08](../v2/08-input-keyboard-mouse-toolbox.md)); opening it unfolds raised keys like a drawer |
| Device cards | Floating glass tiles with a soft parallax; connected devices show a glowing "bridge" line between them |
| Plan cards | Tilting 3D cards with a rotating badge |

## 4. Motion language

| Moment | Animation |
|---|---|
| App open | Keys rise into place one after another |
| Connect | A light "bridge" draws between two device icons and clicks into place |
| Disconnect | The bridge snaps, both ends dim, keys pop up |
| Away / reconnect | Gentle breathing pulse, then a quick flash on return |
| File transfer | Particle stream along the bridge, speed follows real throughput |
| Clipboard copy/paste | A small chip flies from device to device |
| Permission toggle | Switch clunks, ring ripples |
| Error | Short horizontal shake plus red edge, never a long blocking animation |
| Premium unlock | Lock-opening sequence (only after the premium switch is ON) |
| Screen transitions | Shared-element depth transitions, 200-350 ms |

Rules: no animation on or over the remote video; no animation longer than 600 ms in the critical path; **Reduce motion** setting replaces all with fades; battery saver and low-end devices auto-lower effects; animations run on the GPU and never on the network or input threads.

## 5. Themes (choose in setup, change any time)

| Theme | Idea |
|---|---|
| Midnight Deck | Deep navy, cyan glow (default dark) |
| AMOLED Black | True black, minimal glow, saves battery |
| Aurora | Violet and green gradients |
| Solar Flare | Warm orange and magenta |
| Steel | Neutral grey metal, serious and calm |
| Paper Light | Bright, high contrast, soft shadows (default light) |
| Neon Grid | Dark with grid lines and bright accents |
| Custom | User picks accent and key style |
| Seasonal (owner-controlled) | Pushed through Remote Config, see [09](09-owner-control-center.md) |

Some themes and key styles are **plan perks** (see [05](05-plans-and-feature-split.md)). Every theme must pass contrast checks.

## 6. Layout rules for the remote session

Same no-overlap rules as [../v2/07](../v2/07-display-modes-desktop-mode.md): the remote surface owns its rectangle; toolbox, keyboard and stats float above it; ad views never appear there ([06](06-ads-admob-plan.md)).

## 7. Implementation notes (proposal)

| Item | Plan |
|---|---|
| Framework | Flutter (Impeller renderer) for all UI |
| Drawing | `CustomPainter`, fragment shaders for gloss/glow, `Matrix4` perspective for tilt |
| Motion | Built-in animation controllers; a lightweight vector-animation library only if it pays for itself (dependency review first) |
| Haptics | Platform haptics with intensity setting |
| Performance guard | Frame-time monitor lowers effect level automatically |
| Design tokens | One token file for colours, depth, radius, timing; themes override tokens |
| Testing | Golden screenshots per theme, frame-time tests, contrast tests, screen-reader pass |

## 8. Acceptance

All screens use the token system; no raw colours in widgets. 60 fps on the reference phone during the device manager and toolbox open/close. Reduce-motion verified. The distinctness test is recorded in the Design DNA file at Phase 4.
