# Pairing, QR and link lifecycle (F7, F10, F6)

## Principles

1. Every pair of devices has its **own** credentials. There is no shared secret between pairs, so breaking one pair cannot hurt another.
2. A QR code, a link and a short code are **single-use, short-lived invitations**, not permanent addresses.
3. There is **no public device ID** that a stranger can type to request a connection. This removes the main scam path of ID-based remote tools.
4. Both devices must approve. Both screens show the other device's name and a short **verification string** to compare.

## Invitation forms

| Form | Content | Lifetime | Notes |
|---|---|---|---|
| QR code | Protocol version, inviter public-key fingerprint, one-time secret (at least 128 bits), connection hints, expiry, requested scope | 5 minutes (60 s in Quick pair) | Regenerated after use, after expiry and on every screen open |
| Invite link | Same data in a custom-scheme link; secret kept in the part that is never sent to any server | Same as QR | Link without the app shows only a safe "get the app" page and carries no secret to a server |
| Short code | 8 digits, paired with a password-authenticated key exchange so an attacker gets one guess per attempt | 2 minutes | For when scanning is impossible (TV across the room) |
| NFC tap (optional) | Same as QR | 60 s | Later phase |

## Pairing flow

1. Device A: **Add device** shows QR/code with its name and fingerprint.
2. Device B scans or types it. B checks the fingerprint and the one-time secret.
3. Mutually authenticated key exchange runs. Both screens show a 6-digit **verification string**; the owner confirms they match (stops man-in-the-middle).
4. Both sides ask for **first-time permissions** (file 06). Default is deny.
5. The pair gets its own **pair key**. Private keys never leave secure storage (file 12).
6. The invitation is destroyed. Its identifier is added to a **tombstone list** so a photo of the QR is useless.

## Per-device QR and link (F7)

Each device keeps its own **Invite slot**. Nothing is permanent.

| Event | What happens to that pair | What happens to others |
|---|---|---|
| Invitation used | Invite dies, new one generated on next display | Nothing |
| Invitation expires | Dies, new one generated | Nothing |
| User taps **Disconnect** or **Revoke** | Pair key, resume tickets, any open invite for that pair are invalidated at once; a new QR/link is required to connect again | Untouched |
| User **blocks** a device | Same as revoke, plus the device is refused before any prompt | Untouched |
| Suspicious activity detected (file 12) | Session suspended; pair marked "needs review"; re-approval needed | Untouched |
| Short network loss, sleep, roaming | **Not** a disconnect: the session resumes with its resume ticket within the resumption window | Untouched |
| Resumption window passed, pair still valid | Reconnect authenticates with the pair key; **no QR needed** | Untouched |
| Strict mode setting "Rotate on any drop" | Even a network drop invalidates the pair (maximum strictness, more re-scans) | Untouched |

Decision **D-04**: the default is "rotate on explicit disconnect, revoke, block or suspicion; resume on network loss". The strict mode is a setting. The owner confirms the default.

## Revocation propagation

- A revocation is a signed record with a counter. It is sent to every connected member immediately and to offline members when they next connect.
- Members check revocations before accepting any session. A revoked device that reconnects is refused before any prompt.
- Clock changes cannot reopen a revoked pair because counters, not timestamps, order the records.
- **Rotate everything** (panic): invalidates all pair keys, all invites and the network root key rotation procedure; all devices must re-pair. Used after a lost admin device.

## Remote (internet) first-time enrollment

Pairing a **brand-new** controller to a home PC while far away is the highest-risk moment.

| Method | Allowed by default? |
|---|---|
| Pair at home first (recommended), then use anywhere | Yes |
| Introduce a new device through an already-trusted controller (that controller approves with biometric) | Yes, with owner confirmation on the trusted device |
| Brand-new device, nobody home, only a code | **No.** Disabled by default. Can be enabled only by a physically present approval on the host |

## Guest sessions (extra E18)

Time-limited, single-use, **view-only by default**, host approves every guest, no persistent pairing, ends automatically, always shows a banner on the host.

## Anti-scam protections

- A pairing request from an unknown device shows a plain warning: "Someone you do not know may be asking for access. Support staff never need you to approve a request."
- Prompt-bombing protection: repeated denied requests from one source get rate-limited, then auto-blocked.
- The host always shows who is connected, since when, what they may do, with a one-tap disconnect (`BLUEPRINT.md` section 20).

## Acceptance (Phase 2 gate)

- Invalid, expired, replayed, reused or unapproved invitations never create trust.
- A revoked pair's old QR/link/code fails on every device.
- Revoking one pair leaves all other pairs working.
- Brute force on short codes is rate-limited and locks.


## Implementation note, 2026-10-29 (QR content and the whole QR flow)

* QR text = `RLD1:` + Base32 of: version, inviter id (16 bytes), expiry, requested scope (opaque bits, `0` = nothing), secret (16 to 64 bytes), up to 4 untrusted connection hints. Code: `shared/identity/src/qr.rs`; model: `tools/reference-model/qr_model.py`.
* Whole flow test: `shared/crypto/tests/pairing_flow.rs` (invite, QR text, scan, handshake with the QR secret, six-digit code, first message, invite destroyed, tombstone).
* Safety points proven by tests: wrong secret fails and counts toward the lockout; someone with the secret but another identity is refused (`WrongPeer`); expired QR refused before any connection; a handshake that ends after expiry is refused at `redeem`; the secret never shows in `Debug` output.
* **Not done yet:** drawing the QR image and scanning with the camera (app work; the camera permission will be asked for first), invite link form, 8-digit short code with a password-authenticated key exchange, NFC, the first-time permission prompts, the tombstone list kept in storage between runs.


## Implementation note, 2026-10-30 (pair secret, step 5 of the lifecycle)

Step 5 ("the pair gets its own pair key") is **not built yet**. Planned design, decision **D-41**: after the handshake the scanning device creates 32 random bytes with the platform's secure random generator, sends them once inside the encrypted channel, and both devices keep them in secure storage as the **pair secret**; `rld_crypto::discovery_key` derives the discovery key from it. The test `after_pairing_a_secret_sent_over_the_channel_gives_both_devices_the_same_discovery_tags` shows both sides ending with the same tags. Still to build: the wire message in `rld-protocol`, secure storage, deletion on Disconnect or Block (`PairState` key action `InvalidateKeys`), and rotation on "Rotate everything".


## Implementation note, 2026-10-30 (later): step 5 built

The pair secret now exists in code: `rld_protocol::Message::PairSecret` (kind 7, 32 bytes, never printed, all-zero refused), `rld_crypto::PairSecret` (made only from bytes that the platform's secure random generator supplies), `seal_pair_secret` (scanner side) and `SecretReceiver` (host side: accepts exactly one valid pair-secret packet; a packet of another kind, a replay or a second secret is refused). Test: `the_pair_secret_is_accepted_once_and_never_twice`. Status: **Built-untested** until the next `ci-check`. Still to build: secure storage on each platform, deletion on `KeyAction::InvalidateKeys`, rotation on "Rotate everything", the app code that asks the platform for the random bytes.


## Implementation note, 2026-10-31 (whole ceremony in the app core)

The full lifecycle of steps 1 to 6 now exists as one tested flow in `app/rust/src/ceremony.rs` (two cores, bytes only): invite with 5-minute life, scan, handshake with the QR secret and inviter pinning, six digits on both screens, pair secret sent once inside the channel, invite used up only when the host finishes, pair stored by the platform. Failure cases covered by tests: different digits, expired QR, host confirming after expiry, replayed secret packet, damaged identity store. **Not yet built:** the host's attempt limiter around failed handshakes (`AttemptLimiter` exists but is not connected), invite link, short code, NFC, the permission scope screen (what the new device may do), and the first-time prompts. Status: **Built-untested** until the next `ci-check`.
