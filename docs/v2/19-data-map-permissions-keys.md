# Planned data map, permission plan and key register

These are the **planned** versions of `DATA_MAP`, `PERMISSIONS` and `KEY_REGISTER`. No values, no secrets. They are checked for drift when code exists (declared = used = documented).

## 1. Data map

Classes: C0 public, C1 internal, C2 personal, C3 sensitive, C4 secret/critical.

| Data | Class | Stored where | Retention | Leaves device? |
|---|---|---|---|---|
| Device private keys | C4 | Hardware/OS secure storage | Until rotation or removal | Never |
| Pair keys, resume tickets | C4 | Secure storage | Until revoke or expiry | Never |
| Invite secrets | C4 | Memory only, then hash tombstone | Minutes | Only inside the QR/link shown to the peer |
| Permission grants, app policy | C2 | Local encrypted store | Until changed | To the paired peer for enforcement |
| Device names, public keys | C2 | Local | Until removal | To members |
| Audit log | C3 | Local, hash-chained, size-limited | User-set, default 90 days | Only on explicit export |
| Clipboard history | C3 | Local, TTL; pinned items encrypted | TTL default 30 min | Only to peers with grant |
| Transfer history | C2 | Local metadata | User-set | No |
| Received files | C3 | "Received" area | Until the user moves or deletes | No |
| Screen, audio, camera, mic, input streams | C3 | Memory | Streaming only | Only to the authorised peer, end-to-end encrypted |
| Health check results | C2 | Local | Last N runs | No |
| Crash reports | C2 | Local, redacted | Until deleted | Only if the user sends them |
| Analytics, advertising IDs | - | **Not collected** | - | - |

**Third-party register:** none by default. If a relay or signaling helper is used (file 04), it is listed here with exactly what it sees (IP, sizes, timing, ciphertext) and its operator.

**Deletion:** "Remove device" deletes its pair key, grants, policy and history; "Wipe app data" deletes everything local; uninstall removes the rest.

## 2. Permission plan

Tiers from the process: **A** add directly, **B** add directly with a narrower mechanism, **C** never add silently (needs the owner's decision D-05).

| Permission / capability | Platform | Feature | Tier | Notes |
|---|---|---|---|---|
| Network access | All | Everything | A | |
| Nearby devices / Bluetooth scan and connect | Android, iOS, desktop | Discovery, HID | A | Declare not used for location where true |
| Local network access | iOS, macOS | LAN discovery | A | Explained prompt |
| Camera | All | Remote camera, QR scan | A | Just in time; indicator |
| Microphone | All | Phone as mic, voice to assistant | A | Just in time; indicator |
| Screen capture consent | Android, iOS, macOS, Windows, Linux | View/mirror/cast/record | A | System consent each time where the OS requires |
| Foreground service (media projection, camera, microphone, data transfer) | Android | Sessions, background | A | Visible notification |
| Notifications | Android, iOS | Indicators, prompts | A | Request at first long task |
| Files | Android, iOS | Transfer | B | System pickers, scoped storage, not broad storage |
| Photos | Android, iOS | Send photos | B | System photo picker |
| Biometrics | All | Local re-auth | A | |
| Motion sensors | Phone | Air mouse | A | No special permission at normal rates |
| Wi-Fi state change | Android | Radios | A | Mostly prompts the user, cannot toggle silently |
| Accessibility service | Android | Control path 3 | **C** | Blocked while Advanced Protection is on (Android 17+); explained opt-in only |
| Notification listener | Android | Notification mirror (E5) | **C** | Owner gate |
| All-files access | Android | Full remote storage | **C** | Owner gate; default is picker-based |
| Query all packages | Android | App list for per-app policy | **C** | Owner gate; narrower queries preferred |
| Draw over other apps | Android | Floating overlays outside the app | **C** | Not planned |
| SMS / call log | Android | Calls and SMS (E6) | **C** | Owner gate; not planned |
| Screen recording, Accessibility, Input monitoring | macOS | Capture, input | System prompts | Explained step by step |
| Administrator elevation / service install | Windows | Lock screen, UAC, secure attention | **C** | Only for the small service; explained; never silent |
| Broad filesystem / device access | Linux packaging | Files, input | **C** | Prefer portals |
| Local network firewall exceptions | Windows, macOS, Linux | LAN listening | A | Explained prompt |

Declaration files per platform (manifests, entitlements, capabilities, packaging permissions) are generated and kept in sync when code exists. Purpose strings are specific and honest, in each supported language.

## 3. Key register (no values)

| Key | Owner | Where stored | Rotation | Revocation | Recovery |
|---|---|---|---|---|---|
| Device identity key | Each device | Secure hardware/OS store | On schedule and on suspicion | Signed revocation record | Re-pair |
| Pair key (per pair) | Each pair | Secure storage | Periodic rekey; on revoke | Invalidate both sides | Re-pair |
| Session keys | Each session | Memory | Per session; rekey by time/volume | End session | New session |
| Network root key | Admin devices | Secure storage | On admin loss ("rotate everything") | Replace and re-pair | Re-enrol by physical access |
| Resume tickets | Each pair | Secure storage | Short life | Invalidate on revoke | New handshake |
| Local data key (history, pins) | Each device | Secure storage | On wipe | Delete | Not recoverable by design |
| Release signing keys | Project owner | Offline hardware or managed signing service | Per policy | Publish revocation, move to new key | Documented in release runbook |
| Update-metadata keys | Project owner | Offline | Per policy | Rotate with threshold signing if available | Documented |
| Store accounts (Play, Apple, Microsoft) | Project owner | Account with two-factor | - | - | Account recovery plan |

## 4. Drift checks (when code exists)

1. Manifest permissions = permissions used in code = this table.
2. A new permission or capability fails CI until it is documented here.
3. Data map is updated when any new stored or transmitted field appears.
4. Key register is updated for every new key type.

## Round 2 additions (2026-10-18)

Accounts, billing, ads, lease and notification data, and the new threats T-31..T-42 are listed in `../v3/14-privacy-security-amendments.md`. New key types (lease signing key, webhook secret, payment-provider secret, vault hardware keys A and B) are described in `../v3/08-premium-lock-four-layer.md` section 9.
