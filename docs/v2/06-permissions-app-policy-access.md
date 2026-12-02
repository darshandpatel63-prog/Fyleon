# Permissions, app policy and access control (F8, F10, F24)

Every device is the **owner of its own rules**. Nobody else can change them remotely.

## Three layers

| Layer | Question | Default |
|---|---|---|
| L1 Inbound policy | Who may connect to me at all? | Deny unknown; ask for known |
| L2 Capability grants | What may a connected peer do? | Everything off |
| L3 App policy | Which apps may that peer see or control? | All hidden |

All checks run **on the device being accessed**, on **every request**, not only at pairing (`BLUEPRINT.md` Phase 3).

## L1 Inbound policy (who may connect)

| Mode | Behaviour |
|---|---|
| Ask every time | Prompt shows who, what, how long |
| Auto-accept trusted | Only for pairs the owner marked trusted, only for the capabilities already granted |
| Schedule | Allowed only in chosen time windows |
| Network scope | Allow LAN only, or LAN + internet |
| Block list | Refused before any prompt |
| Do not disturb | Refuse everything except trusted admin devices |

Powers every device has: accept, refuse, **disconnect anyone at any time**, block, view who is connected, **Disconnect all**, panic (rotate everything).

## L2 Capability grants

Extends the capability registry in `BLUEPRINT.md` section 8. Each item is granted **separately** per peer, each can be time-limited ("for 1 hour").

| Group | Capabilities |
|---|---|
| Display | view screen, view audio, record, monitor selection, view single app, view full desktop |
| Input | pointer, keyboard, text/IME, gamepad, send special combos, assistant trigger |
| Files | browse, read/download, write/upload, rename/move, delete (confirm), search |
| Clipboard | receive from peer, send to peer, history access |
| Media | camera, microphone, speaker (play my audio there / play theirs here), cast |
| System | device info, battery, notifications mirror, power actions (lock, sleep, restart, shutdown), wake, task list, terminal |
| Network | allow forwarding (chain), act as hub for me |

Everything not listed is not granted. A grant never implies another grant.

## L3 App policy (F8)

For each peer and each app, one of four states:

| State | Meaning |
|---|---|
| Hidden | The peer cannot see the app exists, cannot see its window, cannot receive its notifications |
| View only | Visible, no input accepted |
| Controllable | Visible and input accepted |
| Ask | The owner is prompted when the peer touches it |

Policy presets for speed: **Full trust**, **Work**, **Family**, **Guest**, **View only**, **Custom**.

### How apps are identified

| OS | Identity |
|---|---|
| Windows | Executable path + code-signing publisher + window handle |
| macOS | Bundle identifier + signing identity |
| Linux | Desktop file / app-id, Flatpak id |
| Android | Package name + signing certificate |

### How it is enforced, and where it is only best-effort

| Mechanism | Detail |
|---|---|
| Window-scoped capture | Capture only allowed windows where the OS supports per-window capture (Windows, macOS, Linux portals; Android single-app sharing on recent versions, *unverified*) |
| Input filtering | Inject input only into a window that belongs to an allowed app and currently has focus; drop otherwise |
| Safe blank | If the foreground switches to a non-allowed window, send a blank/placeholder frame, never a leaked frame |
| Notification filter | Mirrored notifications pass the same app policy |

Honest limits (shown in the UI as "Best effort"):

- System dialogs, UAC prompts, pop-ups from other processes and the lock screen may appear outside any window the policy covers.
- On Android without full-screen sharing, per-app control depends on the capture mode.
- "Full desktop" mode cannot filter apps; it is a separate, clearly labelled capability.

## Per-device permission screen

Extends the example in `BLUEPRINT.md` section 9. For each paired device:

- Toggle groups (Display, Input, Files, Clipboard, Media, System, Network).
- App list with Hidden / View / Control / Ask.
- Time limit per grant.
- **Disable all permissions** and **Disconnect** buttons.
- Last activity, last 20 events, current session.

## Prompt design (first-time approval)

The prompt always states: **who** (name, type, fingerprint), **what** (capability in plain words), **for how long**, **what could go wrong**. Options: Allow once, Allow for a time, Always for this device, Deny, Block. Never a pre-ticked box.

## Unattended access policy (home PC from anywhere)

| Rule | Detail |
|---|---|
| Opt-in per peer | Owner enables it per controller device, with biometric/PIN confirmation on the host or trusted controller |
| Second factor | Controller must pass device biometric/PIN at connect time |
| Visible | Host shows an indicator while connected and sends a notification to other devices of the network |
| Time and place limits | Optional schedule, optional network scope |
| Auto-lock | Option to lock the host when the session ends (extra E38) |
| Revocable | One tap from any admin device |

## Android permission note

Some Android permissions needed for these features are **Tier C** (never added silently): Accessibility service, draw-over-other-apps overlay, all-files access, query-all-packages (needed to list apps). The plan lists them, explains why, and needs the owner's decision (**D-05**) before they are added. See [19](19-data-map-permissions-keys.md).

## Acceptance (Phase 3 gate)

- A capability that is not granted or has been revoked is rejected every time.
- Revoking one capability keeps the pairing and all other capabilities.
- Disconnect or revoke stops the affected streams within about one second (design target).
- A hidden app is not visible in window lists, frames, notifications or file-open dialogs shared with that peer.
