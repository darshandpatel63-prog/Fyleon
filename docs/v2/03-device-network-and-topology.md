# Device network and topology (F2, F4, F11, F19, F24, F25)

## Concept: Personal Device Network (PDN)

A PDN is the set of devices that belong to one owner (or a small trusted group such as a family). It is **not a cloud account**. It is a set of keys.

- The first device creates the **network root key** locally. No server is involved.
- Every device has its own device key pair.
- Admin devices can add and remove members by signing **membership certificates**.
- Being a member lets a device **discover** others and **request** things. It grants **no capability** by itself. Capabilities stay per pair, per feature, per app (file 06). This keeps `BLUEPRINT.md` section 8 true: "a permission granted once must not silently grant unrelated capabilities".

Why: with N devices, pairing every pair by QR would need N(N-1)/2 scans. With a PDN, a new device scans **once** and the other members learn about it through signed membership. Each pair still asks for first-time consent at first use, just in time.

## Topologies

| Name | Shape | Example | Notes |
|---|---|---|---|
| Star | one controller, many hosts | Phone controls 3 laptops, a PC and a TV | Controller keeps one session per host |
| Mesh | everyone with everyone | Phone, 3 laptops, TV all linked and linked to each other | Sessions are independent edges |
| Hub | one device coordinates | Old laptop or Raspberry Pi acts as the "server" for a family group | Relay, presence, wake proxy, always-on rendezvous; sees only ciphertext |
| Chain | A controls B which shows C | Phone to PC to TV | **Off by default.** B must explicitly allow forwarding, per hop, to avoid a confused-deputy attack |

## Session graph

Everything is modelled as edges between devices.

- **Session**: initiator, target, granted capability set, list of streams, start time, limits.
- **Stream**: video, audio, input, clipboard, file chunk, camera, mic, control. Each stream has a priority class (file 13).
- Sessions are **isolated**: separate keys, separate permission checks, separate resource budgets. Closing one never corrupts another (acceptance gate, `BLUEPRINT.md` Phase 12).
- A device can be controller in one session and host in another at the same time (F25).

## Required scenarios

| ID | Scenario | Must work |
|---|---|---|
| S1 | One phone + 3 laptops + 1 desktop + 1 TV, all linked, all linked to each other | Phone controls any of them; laptops send files to each other; TV shows any one of them |
| S2 | Two phones/tablets linked; a third phone + a laptop join | Any can view or control any other, within granted permissions |
| S3 | TV shows the phone in desktop mode, a keyboard/mouse (or another phone) controls it | See file 07 (phone-as-host limits apply) |
| S4 | No router: phone hotspot or Wi-Fi Direct group of 4 devices | Local mesh works fully offline |
| S5 | Home PC reachable from abroad, phone on mobile data | Direct if possible, relay if not (file 04) |
| S6 | Phone controls Computer A while sending a file to Computer B and the tablet views Computer A | Three concurrent sessions, no lag spike on the screen stream |
| S7 | One device's QR is revoked | All other pairs keep working untouched |

## Device manager ("Active devices")

One screen on every device:

- Device name, type, icon, network path (LAN / Wi-Fi Direct / internet direct / relay), latency, battery.
- Running sessions with capability chips (screen, input, files, clipboard, camera, mic, audio).
- One tap: **Disconnect**, **Pause**, **Mute camera/mic**, **Revoke one capability**, **Block**.
- Big **Disconnect all** control (also in the notification, the quick tile and on the watch).

## Hub mode ("use another as server")

- Any capable device can volunteer as hub. The owner chooses it; it is never automatic across trust boundaries.
- Hub functions: relay for peers that cannot reach each other, presence list, **Wake Proxy** (wakes sleeping PCs on the same LAN), encrypted mailbox for pending invites, time source.
- Hub **never** holds plaintext screens, files, clipboard or keys. It forwards ciphertext and keeps only small routing state in memory.
- Hub failure: peers fall back to direct paths or elect another hub; sessions that were direct are unaffected.

## Scaling targets (design targets, unverified until measured)

| Item | Target |
|---|---|
| Devices in one PDN | up to 16 |
| Simultaneous active sessions per phone | 4 video + any number of control/file edges |
| Simultaneous viewers of one host | 3 on reference hardware, with encode-once, send-many when settings match |
| Hardware encoder session limits | Fall back to shared encode, lower layers, or software encode (documented per GPU) |

## Presence and discovery privacy

Devices announce themselves only to members. Announcements use rotating keyed identifiers, so a stranger on the same Wi-Fi cannot list or fingerprint the owner's devices (file 12).

## Round 4 pointer (2026-10-18)

When devices sign in with the same account they form a Personal Device Network automatically: approved by an existing device (membership certificate), linked with **zero permissions**, plan-based limits of 5, 11, 18 or unlimited devices. See [../v3/21](../v3/21-account-device-profiles-auto-link-limits.md).
