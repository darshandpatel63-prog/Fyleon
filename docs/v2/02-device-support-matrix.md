# Device support matrix (F1)

Honest rule: a device family is listed here only with what its OS really allows. Items marked *unverified* come from general knowledge and must be re-checked in Phase 1 (see [17](17-study-report.md)).

## Roles a device can play

A device declares its roles in a signed **Capability Manifest**. Roles can be combined and change at runtime.

| Role | Meaning |
|---|---|
| Controller | Views and controls another device |
| Host | Is viewed and controlled |
| Display sink | Shows another device's screen (TV, monitor, tablet) |
| Input source / target | Sends or receives keyboard, mouse, touch, gamepad |
| File endpoint | Sends and receives files |
| Clipboard peer | Shares clipboard items |
| Audio source / sink | Provides or plays sound |
| Camera / mic source | Provides camera or microphone |
| Hub | Relays and coordinates a group (the "server" idea) |
| Approver | Only approves pairing and actions (smart watch) |

## Support tiers

| Tier | Meaning | Devices |
|---|---|---|
| 1 | Full product, tested on real hardware before release | Android phone/tablet, Windows, macOS, Linux |
| 2 | Client plus a limited host, or reduced feature set | iOS/iPadOS, Android TV / Google TV / Fire TV, ChromeOS, Wear OS |
| 3 | Companion or optional | watchOS, tvOS, Samsung/LG TV web apps, browser client (decision D-07), Raspberry Pi |
| 4 | Not realistic | game consoles, cars, closed IoT, smart speakers |

## Per-device capability table

Legend: **F** full, **A** adapted (workaround or extra permission), **L** OS-limited, **N** not available.

| Device | Controls others | Can be controlled / viewed | Notes |
|---|---|---|---|
| Android phone/tablet | F | View: A. Control: L | Screen capture needs the system capture consent. Injecting taps needs Accessibility (restricted, see below) or a user-enabled debugging helper |
| iPhone/iPad | F | View: L. Control: N | No public API to inject input into other apps; screen broadcast is possible but limited |
| Windows PC/laptop | F | F | Elevated windows, UAC and the lock screen need a signed service component |
| macOS | F | F (after user grants Screen Recording + Accessibility) | Notarized app required |
| Linux | F | X11: F. Wayland: A (portals, compositor-dependent) | Headless/server use needs extra setup |
| ChromeOS | A | L | Runs the Android app or a Linux container |
| Android TV / Google TV / Fire TV | A (D-pad UI) | Display sink F, host L | 10-foot UI, pairing code shown big |
| Samsung Tizen / LG webOS TV | L | Display sink only | Web-app client; *unverified*, Tier 3 |
| Apple TV | L | Display sink only | *unverified*, Tier 3 |
| Wear OS watch | Approve, quick actions | N | No screen remote; presenter clicker, lock, find-phone, approve pairing |
| Apple Watch | Approve, quick actions | N | Same, Tier 3 |
| Browser (any device) | A | N | WebRTC-style fallback for devices where no app can be installed. **Needs owner decision D-07** |
| Raspberry Pi / small Linux | F | A | Good always-on hub |
| Consoles, cars, smart speakers | N | N | State plainly that reach is not realistic |

## Verified platform facts that shape this plan

| Fact | Effect on the plan | Source |
|---|---|---|
| Android 17 Advanced Protection Mode blocks the Accessibility API for apps that are not genuine accessibility tools and revokes existing grants | Controlling an Android phone through Accessibility will stop working for users who turn Advanced Protection on. A second input path is required (see 07) | Android Authority, The Hacker News, March 2026 |
| Android developer verification: registration required for apps on certified devices; starts 2026-09-30 in Brazil, Indonesia, Singapore, Thailand; global in 2027 | Decide Play Store vs direct APK early; register the developer account now | Android Authority, 2026-06-18 |
| scrcpy shows that, over USB or wireless debugging, Android supports virtual displays, audio forwarding (Android 11+), camera mirroring (Android 12+) and virtual keyboard/gamepad input | Basis for the privileged helper path for Android desktop mode (see 07) | scrcpy repository and releases |

## Android host: control paths in order of preference

| Path | Needs | Limits |
|---|---|---|
| 1. View only (screen capture) | System capture consent, foreground service with a visible notification | No control |
| 2. Control via **user-enabled debugging helper** (wireless debugging paired by the user on the phone) | User turns on developer options and pairs once | Setup friction; some OEMs restrict; not for ordinary users by default |
| 3. Control via Accessibility service | User enables the service; declared honestly | Blocked when Advanced Protection is on (Android 17+); store policy scrutiny; Tier C permission, owner must approve (D-05) |
| 4. Phone acts as **Bluetooth HID** keyboard/mouse **to** another device | Android Bluetooth HID device profile (*unverified exact API level*) | Controls other devices, not the phone itself |
| 5. OEM integrations (Samsung DeX, Motorola Ready For) | Vendor features | Not controllable by us; we only interoperate by plain keyboard/mouse input |

The UI must tell the user, in plain words, which path is active and what is not possible.

## iOS and iPadOS reality

- Our app can **control** other devices and **share** its screen in a limited way.
- Nobody can remote-control an iPhone from outside the OS sandbox. The plan says so instead of faking it.
- Camera, microphone and clipboard are foreground-oriented; background use is restricted. Document per feature.

## Minimum OS versions

Not decided yet. Proposed in file 16 (D-08) and to be fixed at the Phase 1 stack freeze after a search of current OS adoption and API availability.
