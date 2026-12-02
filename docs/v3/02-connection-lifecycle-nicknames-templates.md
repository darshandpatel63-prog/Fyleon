# Connection lifecycle, nicknames and permission templates (G1-G6)

This **extends** [../v2/05](../v2/05-pairing-qr-link-lifecycle.md) and [../v2/06](../v2/06-permissions-app-policy-access.md).

## 1. Connection states

| State | Meaning | Who causes it | Reconnects by itself? |
|---|---|---|---|
| Connected | Session is live | - | - |
| Away | Device is off, asleep, out of range, or app was closed by the OS | Power, network, OS | **Yes**, when the device is back |
| Paused | User stopped the session but kept trust | User, in the app | No, until the user taps **Resume** |
| Disconnected | User ended the connection | User, in the app | No. Needs a new approval or QR (rule below) |
| Blocked | Device refused before any prompt | User | No |
| Needs review | App suspended the pair after a security finding | App | No, until the owner reviews |

### Rules

1. **Power off, restart, sleep, Wi-Fi change, app killed by the OS = "Away", never "Disconnected".** The pairing and its keys stay. When the device is on again, discovery plus the pair key reconnect it **without a QR and without a prompt** (G1).
2. **Only an explicit user action** in the app ends a connection (G2): Disconnect, Block, Revoke. No timer, no error and no crash may turn a trusted pair into "Disconnected".
3. Auto-reconnect is a per-device setting, **on by default for trusted pairs**, with a visible "reconnected" notice and an entry in the audit log.
4. Host devices that restart start the agent at boot (visible indicator, never hidden) so "Away" ends quickly. Phones use the foreground service where the OS allows; if the OS stops it, the app reconnects when the user opens it or when a push-free wake signal arrives (nearby discovery).
5. A reconnect never widens permissions. It restores exactly the grants that existed.
6. What counts as "disconnect = new QR" (decision D-04 from v2): **Disconnect** and **Block** invalidate the pair's keys; the next connection needs a new QR. **Pause** does not.

## 2. Disconnect controls (G3)

| Control | Where | Effect |
|---|---|---|
| **Disconnect** (per device) | On every device card, in the toolbox, in the notification | Ends that pair only; invalidates its keys (rule 6) |
| **Pause / Resume** (per device) | Same places | Stops streams, keeps trust |
| **Select and disconnect** | Device manager: long-press or "Select" button, tick devices, tap Disconnect | Ends only the ticked pairs |
| **Disconnect all** | Device manager top bar, notification action, quick tile, watch | Ends every pair, with one confirmation (skippable in settings) |
| **Panic** | Settings and notification | Disconnect all **and** rotate keys (v2 E20) |

Each action shows a short result ("3 devices disconnected") and an **Undo for 5 seconds** for Pause only (a disconnect cannot be undone because keys are gone).

Every device decides for itself. A phone can disconnect a laptop and a laptop can disconnect the phone; neither can disconnect a third pair it is not part of.

## 3. Names (G4, G5)

Each device carries **two names** that are shown together as `Nickname · Original name`.

| Name | Who sets it | Who can edit | Stored where |
|---|---|---|---|
| **Profile name** | The device itself, in its own profile (for example "Darshan's Laptop") | Only that device's owner on that device. **Others cannot change it** | Signed inside the device's profile card |
| **Nickname** | Each viewer, for their own use | Editable any time by that viewer, on their own device only | Local to the viewer. Never sent to the other device or any server |

So one phone can nickname a laptop "Office PC" while the tablet calls the same laptop "Dad's PC".

### Device info card (read-only for everyone except by changing the device itself)

Type (phone, tablet, laptop, desktop, TV, watch, other), manufacturer, model, OS and version, app version, public-key fingerprint (short form), roles it supports, first paired date, last seen, network path, battery where allowed.

The card is **signed by the device's key**. A viewer cannot edit it. If it changes (new OS version) the viewer sees "profile updated"; if the model or type changes unexpectedly the app warns, because that may mean a different device is pretending.

## 4. Permissions per device with templates (G6)

### Templates

A **Permission template** is a named bundle of the groups in v2/06 (Display, Input, Files, Clipboard, Media, System, Network) plus an app-policy list.

| Built-in template | Idea |
|---|---|
| View only | See the screen, nothing else |
| Family | View, input, clipboard, file receive; no system or terminal |
| Work | View, input, clipboard, files, media; no power actions |
| Full trust | Everything except terminal and delete (those still ask) |
| Guest | View only, time-limited, one session |
| Custom | Owner-made |

### How the owner uses them

1. **Set a common template first** (the "Default for new devices" and "Apply to selected devices").
2. **Select several devices** and apply the template in one step.
3. **Edit any one device afterwards**: every item shows whether it is **Inherited** from the template or **Overridden** for this device. A small chip marks overrides.
4. **Change the template later**: choose "Update inherited items only" (overrides are kept) or "Reset these devices to the template".
5. **Reset one device** to the template with one tap.

### Rules that never change

- A template can only **grant**. The prompt on first use of a sensitive capability (camera, microphone, terminal, delete, unattended access) still appears unless the owner marked that exact device as trusted for that exact capability.
- Applying a template never raises permissions on a device that is **Blocked** or **Needs review**.
- Template changes are written to the local audit log.
- Everything is stored on the owner's device; nothing goes to Firebase.

## 5. Device manager screen (summary)

List or grid of devices with: nickname, original name, state chip (Connected, Away, Paused), path, latency, battery, active capability chips, a three-dot menu (Disconnect, Pause, Permissions, Rename nickname, Block, Info). Top bar: Select, Disconnect all, Add device, search. Built with the 3D design system in [03](03-ui-ux-3d-design-system.md).

## 6. Acceptance

- Power-cycle a paired device: it returns to Connected with no QR and no prompt, with the same grants.
- Kill the app on the host: state becomes Away, never Disconnected; reconnect restores it.
- Disconnect from the app: the old QR, link and keys fail; the new connection needs a fresh QR.
- Select 2 of 4 devices and disconnect: only those 2 end; the other 2 keep streaming.
- Nickname edits never appear on the other device. Profile fields cannot be edited from another device.
- Template apply, inherit, override and reset behave as in section 4 on 3 devices.


## Implementation note, 2026-10-29 (`shared/session`)

Rules 1 to 5 above are now also covered by `shared/session` on top of `rld_identity::pairing`: `reconnect.rs` decides when to retry (only an Away pair with auto-reconnect on, waits 1, 2, 4 ... 300 seconds, an immediate try after a sighting of the peer or a network change, nothing while our own network is down), and `table.rs` keeps the host-visible session list and gives back at most the old rights on resume (rule 5). Tests `power_cycle_reconnects_the_session_without_a_prompt` and `user_disconnect_is_final_for_pair_session_and_planner` show G1 and G2 across both layers. Wait times and the 300-second cap are design values, not measured. Status: **Built-untested**.


## Implementation note, 2026-11-06 (reconnect in the app core)

G1 and G2 are now also built as app-core behaviour (`app/rust/src/connect.rs`): a paired device connects again with no QR and no prompt; a device that is not in the list, has lost its keys, shows another key than at pairing, or is Paused, Disconnected, Blocked or NeedsReview is refused after the handshake. Tests include a reconnect over a real TCP socket after both devices were rebuilt from their stored data. Status: **Built-untested**.


## Implementation note, 2026-11-10 (the engine)

G1 and G2 now run as one engine in the app core (`app/rust/src/engine.rs`): it decides when to try again, with which address, and when to refuse, and it keeps the "someone is connected" indicator in step with the live sessions. Status: **Built-untested**; the platform still has to carry out its commands (open a connection, close one, show the indicator).
