# Security, privacy and threat model (F27, F28) — priority number one

**Honest statement:** no software is "100% unhackable" and this plan never claims it. The goal is defence in depth: make attacks expensive, limit damage when something fails, detect problems early, and tell the user the truth. Anything that breaks the endpoint itself (malware already on the host, a user tricked into approving) can beat every protection below; the design reduces that risk but cannot remove it.

Rules inherited from `BLUEPRINT.md`: no custom cryptography, no stealth, deny by default, privacy first.

## 1. Assets and actors

| Assets | Actors |
|---|---|
| Device keys and pair keys; screens; input; files; clipboard; camera/mic; terminal; the user's trust | Stranger on the same Wi-Fi; stranger on the internet; malicious relay operator; stolen paired device; malicious app on a host; scammer who phones the user; malicious file sender; supply-chain attacker; curious bystander; insider with physical access |

## 2. Cryptographic design (proposed; library choices verified at Phase 1)

| Topic | Plan |
|---|---|
| Identity | Per-device long-term key pair (Ed25519-class), stored in hardware-backed or OS secure storage |
| Session | Mutually authenticated key exchange with ephemeral keys (Noise-style or TLS 1.3 / QUIC with raw public keys), **forward secrecy** every session, periodic **rekey** by time and volume |
| Encryption | AEAD (ChaCha20-Poly1305 or AES-256-GCM) for every stream; **no cleartext channel**, including through a relay (end-to-end) |
| Pairing secret | One-time high-entropy secret for QR/link; **PAKE** for short codes; both sides confirm a short authentication string |
| Replay | Per-stream counters, nonces, session binding; 0-RTT disabled for control and input |
| Post-quantum | Hybrid key exchange as a P2 option when audited libraries are available (decision D-10) |
| Libraries | Mature, audited, memory-safe where possible (for example rustls, snow, RustCrypto/ring-class); never hand-written primitives |

## 3. Key storage

| Platform | Storage |
|---|---|
| Android | Keystore, StrongBox when present |
| iOS / macOS | Keychain, Secure Enclave for identity keys when supported |
| Windows | TPM-backed key storage / DPAPI-class protection |
| Linux | Secret Service / TPM; if neither exists the user is told and chooses a passphrase-protected key file; **never silent plaintext** |

Sensitive actions (enable unattended access, full file access, terminal, delete, change permissions, rotate keys) need a **local re-authentication**: biometric, PIN or device password.

## 4. Network exposure

- No listening port until a feature needs it; bind only to needed interfaces; close on idle.
- **Private discovery:** presence announcements use rotating keyed identifiers, so only members can recognise a device; strangers see nothing useful.
- Rate limits and lockouts on every unauthenticated path; strict size/time limits on handshake messages; cheap rejection of garbage (anti-amplification).
- The relay (if used) is a dumb forwarder of ciphertext and cannot read, alter undetected, or replay.

## 5. Process isolation (hosts)

| Part | Rule |
|---|---|
| Network engine | Separate from UI; minimal privileges; parses untrusted input in memory-safe code |
| Capture and input | Small helper per OS with the least permission needed |
| Windows | A small privileged service (only for lock screen/UAC/secure-attention needs) talks to the user-session agent through a locked-down pipe; the service accepts only authorised, minimal commands |
| macOS / Linux | Helper processes with sandbox/portal permissions; no root daemon unless unavoidable and then minimal |
| UI | No network parsing; no secrets |

## 6. Threat register (STRIDE style, each linked to controls and tests)

| ID | Threat | Main controls | Test (planned) |
|---|---|---|---|
| T-01 | Man-in-the-middle at pairing | Mutual authentication, short authentication string, one-time secret | Pairing MITM test |
| T-02 | QR/link photographed or shoulder-surfed | Single-use, 5-minute expiry, tombstones, on-screen countdown | Replay of used QR |
| T-03 | Brute force of short code | PAKE, attempt limits, lockout, new code | Rate-limit test |
| T-04 | Replay of captured traffic | Counters/nonces, session binding | Replay test |
| T-05 | Downgrade to weak protocol | No weak versions; fail closed | Downgrade test |
| T-06 | Relay compromise | End-to-end encryption, authenticated peers | Malicious-relay test |
| T-07 | Stolen paired phone | Local biometric gate for sensitive actions, remote revoke, time-limited grants, auto-lock | Revocation latency test |
| T-08 | Malicious paired peer asks for more power | Deny-by-default, per-capability prompts, no silent upgrades | Capability-escalation test |
| T-09 | Confused deputy via chaining | Chain off by default, per-hop consent | Chain test |
| T-10 | Clipboard sniffing or leak | Per-peer clipboard grant, sensitive-flag filter, TTL, indicator | Clipboard grant test |
| T-11 | Keylogging through input stream | Input flows one way unless granted; host indicator | Input isolation test |
| T-12 | Malicious file (malware) | Received-area, Mark of the Web, no auto-run, warnings, scan hook | File policy test |
| T-13 | Path traversal, zip-slip, symlink, name spoof | Sanitising, no symlink follow, no auto-extract | Fuzz and path tests |
| T-14 | Decompression/size bombs, memory exhaustion | Limits on size, count, depth, ratio | Limit tests |
| T-15 | LAN scanning / discovery enumeration | Private discovery, no open ports | Scan test |
| T-16 | Denial of service | Rate limits, quotas, cheap rejection, session budgets | Flood test |
| T-17 | Screen content to a wrong peer | Per-session keys, per-edge routing, app policy, safe blank | Cross-session test |
| T-18 | Per-app policy bypass | Window-scoped capture, input filtering, blank on foreground switch | Policy bypass tests |
| T-19 | Scammer calls and asks the user to approve | Scam warning, no public IDs, approval details, anti-prompt-bombing | Usability review |
| T-20 | Unattended-mode abuse by physical access | Second factor, indicator, auto-lock, notifications to other devices | Unattended tests |
| T-21 | Tampered app or rogue update | Signed releases, rollback protection, staged rollout, kill-switch | Update tamper test |
| T-22 | Dependency / build compromise | Pinned deps, SBOM, CI hardening, provenance, review | Supply-chain checks |
| T-23 | Rooted/jailbroken/hooked device | Integrity signals warn and can restrict sensitive features | Integrity tests |
| T-24 | Log tampering / leakage | Local append-only log with hash chain; no secrets in logs | Log tests |
| T-25 | Deep-link/QR phishing with a fake link | Strict link parsing, verified app links, no action without confirmation | Link fuzz |
| T-26 | Session hijack after network change | Re-authentication on path change, binding to keys | Roaming test |
| T-27 | Time/clock attacks | Counters over timestamps; skew warnings | Clock test |
| T-28 | Remote camera/mic abuse | Separate grants, "ask each time", indicators, quick mute | Media consent tests |
| T-29 | Terminal abuse | Separate capability, banner, local re-auth, stop button, target shown | Terminal routing test |
| T-30 | Side channels (frame timing, traffic analysis) | Residual risk accepted and documented | Documented |

Every `T-nn` maps to a control and a test in the **security regression map** (section 10).

## 7. Security Health Check — the app checks itself again and again (F27)

Runs at app start, every 6 hours (settable), on network change, after any permission change, and after app updates. **Everything runs locally; nothing is sent anywhere.**

| Check | What it looks at | If it fails |
|---|---|---|
| App integrity | Signature and build hash; store attestation signals where available | Warn; restrict sensitive features if critical |
| OS health | Missing security patches, unsupported OS, rooted/jailbroken, debugger/hook signals | Warn; optionally block unattended mode |
| Keys | Age, rotation due, secure-storage availability | Prompt rotation |
| Pairings | Unused pairings (30/90 days), expired grants, lingering unattended access | Suggest revoke |
| Exposure | Own listening ports and firewall rules match expectation | Close and warn |
| Permission drift | Granted vs used vs documented | Flag unused permissions |
| Anomalies | Unusual hours, new network, burst of requests, repeated denials, impossible travel between networks | Raise level, require re-approval |
| Dependencies | Signed advisory list (optional fetch or sideloaded file) matched against the software bill of materials | Warn and recommend update |
| Host hygiene | Screen lock, disk encryption, time sync | Advice |
| Active devices | Camera/mic/clipboard/recording indicators actually on | Alert if state mismatch |

Result: a plain **score and a to-do list** (Security Health Center, extra E38). Critical findings can automatically disable unattended access and the riskiest capabilities until the owner reviews.

> **Implementation note (2026-10-18):** the decision logic of this Security Health Check is implemented in `shared/health` (built, untested) and its rules are verified in the reference model. See `../v3/23-implementation-status.md`.

## 8. Privacy and data map (what leaves a device)

| Data | Where it lives | Leaves the device? |
|---|---|---|
| Device keys, pair keys | Secure storage | Never |
| Permission grants, app policy | Local encrypted store | Only to the paired peer as needed for enforcement |
| Audit log | Local, size-limited, hash-chained | Only on explicit export |
| Clipboard history | Local, TTL, encrypted at rest for pins | Only to peers with grant |
| Transfer history | Local, metadata only | No |
| Screens, audio, input, files, camera, mic | In memory/streams | Only to the authorised peer, end-to-end encrypted; a relay sees ciphertext, sizes, timing and IPs |
| Crash information | Local; user may export a redacted report | Only if the user sends it |
| Analytics, ads, tracking | **None** | - |

Full inventory: [19](19-data-map-permissions-keys.md). Privacy laws to check before release: India DPDP Act, GDPR, children's privacy rules (decision D-12).

## 9. Key lifecycle, recovery, updates, abuse (the seven hardening topics)

| Topic | Plan |
|---|---|
| Key lifecycle | Generate on device, never export by default, rotate on schedule and on any suspicion, revoke by signed record, expire invitations quickly. Register without values in file 19 |
| Recovery | No cloud key backup by default. Lost device: revoke from another admin device. All admin devices lost: re-enrol each host by physical access. Optional encrypted key export protected by a passphrase, off by default |
| Supply chain | Few, justified dependencies; pinned versions; reviewed install scripts; software bill of materials; CI with least privilege, protected branches, required review; signed, reproducible-as-possible builds; secret scanning |
| Secure updates | Signed packages; client verifies signature and version order; refuses downgrades; staged rollout; kill-switch and minimum-version gate; update file can be received offline from another device |
| Abuse and fraud | Rate limits, prompt-bombing protection, scam warnings, anomaly ladder (warn, re-authenticate, suspend, revoke), relay quotas if a relay is offered |
| Privacy by design | Table in section 8; no unnecessary data |
| Disaster recovery | Settings export (without keys), re-pair guides, documented recovery runbook before release |

## 10. Security regression map (planned)

Every change that touches pairing, crypto, permissions, transport, files, clipboard, input, media or updates must trigger the mapped tests. In documentation-only mode the map lives here; when code returns it becomes a machine-readable map with a one-command runner in CI.

| Area changed | Run |
|---|---|
| Pairing, invites | T-01 to T-05, T-25, T-03 |
| Permissions, policy | T-08, T-09, T-17, T-18 |
| Transport, relay | T-04, T-05, T-06, T-15, T-16, T-26 |
| Files | T-12, T-13, T-14 |
| Clipboard, input, media | T-10, T-11, T-28 |
| Terminal, power | T-29, T-20 |
| Update, build | T-21, T-22 |

Baseline set always runs: T-01, T-04, T-08, T-12, T-17.

## 11. Store and legal exposure

Remote-control apps are scrutinised by app stores and regulators because they are misused for scams and spying. The plan keeps the safe design anyway: visible persistent indicators, explicit consent, no hidden operation, honest store listing. Store policies change; verify at release time (decision D-06).

## 12. What the owner must still do

Protect all accounts (code host, stores, signing) with two-factor, keep signing keys offline and backed up, never paste real keys into chats, review security health results, install updates, and run the regression suite after every change.


## Implementation note, 2026-10-30 (private discovery, T-15)

Built as pure logic in `shared/crypto` (`discovery_key`, `beacon_tag`) and `shared/discovery`. A beacon is `version | 16-byte tag | port`. The tag is HKDF-SHA256 of the pair's discovery key, the 5-minute slot number and the **sender's** device id, so it is different for each sender and slot, and a stranger cannot link, name or count devices from it. Own echoes are not recognised; strangers and flooding leave no state (the sighting book holds at most one entry per pair); a removed pair stops being recognised at once; recognition accepts the slots before, now and after, and compares all stored tags without stopping early. Limits, stated honestly: a tag is stable for up to 5 minutes, so an observer can follow one beacon during that time; a device that announces for N pairs sends N tags, so announce only for pairs that are Away; the sender's IP address and port are visible as always on a network. A tag is never proof of identity: every connection still needs the full handshake with identity pinning. Status: **Built-untested**. The pair secret itself is not created yet (see D-41).


## Implementation note, 2026-11-03 (QUIC outer layer)

The QUIC adapter (`shared/quic`) treats QUIC only as a pipe: the server makes a throw-away certificate in memory and the client accepts any certificate. This is deliberate and safe only because the Noise channel (QR secret, identity pinning, replay window) is sealed on top of it, so a man in the middle at the QUIC level can stop a connection (denial of service) but cannot read or change anything or pose as a paired device. The crate documentation says never to use it without `Connector` and `Session`. Status: **Built-untested**.
