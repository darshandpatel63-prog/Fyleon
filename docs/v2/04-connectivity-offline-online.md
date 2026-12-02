# Connectivity: offline, online, radios (F3, F6, F28)

## Connection ladder

The app tries the best available path first and keeps the others as fallbacks. It reports honestly which path is in use.

| # | Path | Needs internet? | Use |
|---|---|---|---|
| 1 | USB cable / USB tethering | No | Highest speed, lowest latency, most stable |
| 2 | Same Wi-Fi / LAN, direct | No | Normal home/office use |
| 3 | Wi-Fi Direct, Wi-Fi Aware or phone hotspot | No | No router available; group of devices |
| 4 | Bluetooth LE | No | Discovery, wake-up, proximity pairing, tiny control channel (keyboard/mouse fallback) |
| 5 | Bluetooth classic HID | No | Phone acts as keyboard/mouse for a device that has **no** RemoteLinkDesk app (Android only) |
| 6 | Internet, direct peer-to-peer (hole punching, IPv6 first) | Yes | Different networks, no relay needed |
| 7 | Internet via encrypted relay | Yes | When direct is impossible (strict NAT, carrier NAT) |
| 8 | No path | - | Say so plainly: "No network path to this device" |

Rule: bulk file transfer may use a **different path** from the screen stream so a big transfer never lags the screen (see "Turbo transfer").

## Radios: Wi-Fi and Bluetooth (F3)

The owner wants the app to keep Wi-Fi and Bluetooth on when needed. Reality:

| Platform | What the app can do |
|---|---|
| Android 10 and newer | Cannot silently turn Wi-Fi on or off (*unverified exact version*). The app shows a one-tap system panel or settings shortcut. Bluetooth is enabled through the system dialog. Nearby-device and local-network permissions are requested just in time |
| iOS | Cannot toggle radios. Prompts the user to open Control Center or Settings; local-network permission is required |
| Windows / macOS / Linux | May request radio on through supported APIs; admin rights are never silently used |

Behaviour: the app detects "radio off but needed", explains why in one sentence, and offers a single button. It never loops prompts. Where the OS refuses, the feature degrades with a clear message.

## Offline mode

- The first pairing works with no internet (QR contains everything needed).
- LAN, Wi-Fi Direct, hotspot, Bluetooth and USB paths need no internet at all.
- The app works with **no account** and no cloud sign-in.
- Offline update verification: updates are signed; the app can install an update file received by transfer from another device.

## Online mode: reaching a home PC from anywhere (F6)

Requirements on the home computer:

1. The RemoteLinkDesk **host agent** runs as a background service and starts at boot (visible tray/status icon, never hidden).
2. The computer is awake, or can be woken (Wake Proxy, file 11 E1).
3. **Unattended access** was enabled by the owner **while physically present or via a trusted paired device**, with a second factor (device biometric/PIN on the controller). First-time remote enrollment from far away is **disabled by default** (file 05).
4. Locked screen: the app can show the lock screen but cannot bypass it. The user unlocks with the PC password typed through the keyboard tool, as in any remote tool. The plan never bypasses authentication.

## No owned server: what that means (F28)

Crossing home routers over the internet needs two small helpers. Both are optional and replaceable:

| Helper | Purpose | What it can see | Options |
|---|---|---|---|
| Address discovery (STUN-like) | Tells a device its public address | The device's public IP | Public servers, or the user's hub, or none when IPv6 is open |
| Rendezvous / signaling | Lets two devices find each other | Opaque, encrypted connection offers | See the options below |
| Relay (TURN-like) | Forwards traffic when direct fails | Ciphertext, sizes, timing, IPs | See the options below |

Options for rendezvous and relay (owner decision **D-03**):

| Option | Idea | Pros | Cons |
|---|---|---|---|
| R1 Self-hosted by the owner | One tiny open-source binary on the owner's always-on device or a cheap VPS | Owner controls everything | Needs one always-on machine |
| R2 Home hub | The home PC/Raspberry Pi is the rendezvous (IPv6, UPnP/NAT-PMP/PCP port mapping, dynamic DNS) | No third party | Fails behind carrier NAT |
| R3 Project-run stateless relay (opt-in) | Anyone can use it; no accounts; ciphertext only; quotas | Works for everyone | Has operating cost; legal and abuse duties; the owner said no server, so this stays **off by default** |
| R4 Third-party free infrastructure | Public signaling and relay services | No cost | Third-party availability and metadata exposure |

Honest statement: crossing a strict NAT with **zero** helper is not reliable. The plan guarantees that **no helper stores or can read user data**, not that no helper exists. The app shows which helper is in use and lets the user disable relay entirely (then the connection fails honestly instead of falling back).

## Network change handling

- QUIC-style connection migration and ICE restart: Wi-Fi to mobile data, router change, sleep/wake.
- Sessions survive short loss (default 10 minutes of resumption window, settable). After that the pair key re-establishes the session without a QR; only a revoked pair needs a new QR (file 05).
- Multi-path (optional later): use Wi-Fi and cellular together for stability.

## Turbo transfer (F3, fast data)

- Large transfers open their own streams, optionally on a second interface: Wi-Fi Direct, USB, or a second Wi-Fi band.
- Targets: reach at least 80% of the measured link speed on LAN, saturate USB 3 when cabled (design targets, unverified until measured).
- Bluetooth is for tiny payloads and discovery only; it is never offered as a fast path.
- The screen and input streams keep strict priority (file 13).

## Firewall and exposure

- No port is open until a feature needs it. Listening sockets bind to the needed interface only.
- No manual router port-forwarding is part of the normal flow (`BLUEPRINT.md` section 6).
- Windows firewall, macOS and Linux prompts are explained before they appear.
