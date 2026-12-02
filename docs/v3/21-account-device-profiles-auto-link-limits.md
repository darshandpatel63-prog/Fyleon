# Account device profiles, auto-link and device limits (round 4, G41-G47)

Owner round 4 (2026-10-18). This **extends** [02](02-connection-lifecycle-nicknames-templates.md), [05](05-plans-and-feature-split.md), [07](07-accounts-billing-entitlements.md) and the Personal Device Network in [../v2/03](../v2/03-device-network-and-topology.md).

## 1. What the owner asked

1. Signing in on a phone (Google or email) creates **that phone's profile** under the account, **even without any subscription**.
2. Signing in with the **same account** on a laptop (or any device) creates **another, separate profile** for that device.
3. A subscription belongs to the **account**, so **every device** signed in with that account gets it.
4. Small improvement: devices signed in with the same account are **linked to each other automatically**, from the moment they sign in, with **every permission off**. The owner then enables permissions **separately** per device.
5. New device limits: **Free 5, Premium 11, Premium+ 18, Ultra Premium+ unlimited (25+)**.
6. Free must stay **good enough** that people download and keep the app.

## 2. Rules

| # | Rule |
|---|---|
| R1 | The account is **optional**. Without it everything still works with QR pairing (offline too). The account adds: subscription sync, a device roster, auto-link |
| R2 | Sign-in on a device creates **its own device profile** in the account (the signed device card from [02](02-connection-lifecycle-nicknames-templates.md): name, type, model, OS, app version, public-key fingerprint). One profile per device, never shared |
| R3 | The **plan belongs to the account**. Each signed-in device asks for its own lease ([08](08-premium-lock-four-layer.md)); the lease carries the plan and the device limit. Cancel, refund or expiry closes every device's lock |
| R4 | **Auto-link:** approved devices of one account link to each other without a QR, **with zero capabilities** (section 4) |
| R5 | **New-device approval** (section 3): a stolen password alone must not link a stranger's device to your devices |
| R6 | **Linked is not trusted.** Linking grants nothing. The owner turns permissions on per device, using templates ([02](02-connection-lifecycle-nicknames-templates.md)); sensitive ones still prompt |
| R7 | **Lazy links:** the app keeps a small number of live encrypted channels and opens others on demand, so 25+ devices do not become 300 permanent connections |
| R8 | **Unlink / remove** works per device; removed devices are revoked (signed record) and cannot auto-link again until approved again |
| R9 | **Offline:** a device that has the signed roster cached can find and link to roster members on the same network without internet. First sign-in and new-device approval need internet |
| R10 | The owner can switch auto-link **off** (globally or per device, for example an office laptop) |

## 3. Sign-in on a new device (flow)

1. The user signs in (Google, or email + password with **verified email**).
2. The device creates its **own key pair** in secure storage and sends its **profile card and public key** to the account roster as **Pending**.
3. **First device of the account:** it creates the network root key locally, signs itself in, and shows a one-time **recovery code** to write down.
4. **Any later device:** every already-approved device of that account gets a prompt ("Approve *Darshan's Laptop*? Compare code 482 913") with biometric confirmation. On approval, an existing device signs a **membership certificate** for the new device.
5. Approved: the roster entry becomes **Approved**, the lease is issued (subscription applies), and auto-link starts with zero permissions.
6. Not approved within 10 minutes, or refused: the device stays **Pending**, gets no link and no keys, and the refusing device logs it.
7. **No other device available** (lost phone): the user can **start a fresh network**: old roster entries are removed, the new device becomes the first one, other devices must re-join. The **subscription is not lost** because it lives on the account.

Why: the cloud account proves *who you are*; the certificate signed by one of **your own devices** proves *this device is yours*. A leaked password or a compromised server cannot forge that certificate.

## 4. What "linked, all permissions off" allows

| Allowed (always, nothing to enable) | Not allowed until the owner enables it per device |
|---|---|
| See the device in the list with its **profile name, type, model** and **online / away** | Seeing the screen, any input |
| An authenticated, encrypted **control channel** to ask for permission | Files, clipboard, camera, microphone, speaker, cast |
| Showing a **permission request** prompt on the other device | Device info such as battery or storage, notifications, power actions, terminal |
| Pairing-state changes (Unlink, Block) | Everything else in the capability list in [../v2/06](../v2/06-permissions-app-policy-access.md) |

A device on the same account can **ask**, and the owner decides, exactly like a stranger would, except that no QR is needed.

## 5. Roster data (Firestore, minimal)

> **Superseded by the Round 6 section at the end of this file:** the roster is **no longer stored in Firebase**; it lives on the devices.

`users/{uid}/devices/{deviceId}` holds: public key, signed profile card (name, type, manufacturer, model, OS, app version), status (`pending`, `approved`, `removed`), membership certificate, push token for approval prompts, first and last seen **day** (coarse), and the lease expiry. **Not stored:** nicknames, permissions, templates, IP addresses, screen or file data, anything session-related. Each device writes about one small update a day, which fits the free tier ([20](20-free-only-operating-plan.md)).

The roster is **public-key data signed by devices**, so even if it were altered, devices would reject entries without a valid certificate chain.

## 6. Device limits (decision: plan limit = devices in one account network)

| Plan | Devices in the network |
|---|---|
| Free | **5** |
| Premium | **11** |
| Premium+ | **18** |
| Ultra Premium+ | **Unlimited** (designed and tested for **25+**) |

- The limit is a **signed claim in the lease**; enrollment is checked by the small server part (it counts approved devices) and by peers (a device above the limit is refused by the others).
- **Unlimited** means no plan cap. A **safety ceiling of 100 devices per account** guards against abuse and can be changed by the owner in Remote Config.
- Honest limit: practical speed depends on hardware and network. Unlimited roster size is possible because links are lazy (R7); simultaneous live sessions have their own caps per plan ([05](05-plans-and-feature-split.md)).
- Free-plan limits for devices that never sign in (QR-only networks) are enforced **on the device** and could be bypassed by a modified app. That is accepted: it only affects free users, and higher limits are enforced by the signed lease.
- Downgrade: devices above the new limit become **Paused** (not deleted); the owner chooses which stay active.

## 7. New threats and controls (add to the register as T-43 and later)

| ID | Threat | Controls |
|---|---|---|
| T-43 | Stolen account password adds an attacker's device | Approval by an existing device with biometric, number matching, rate limits, expiry of pending requests |
| T-44 | Server or roster tampering injects a fake device | Membership certificates signed by user devices; peers verify the chain |
| T-45 | Approval prompt spam (prompt bombing) | Rate limit per account, auto-block repeated refusals, one pending request per device |
| T-46 | Auto-link used for lateral movement after one device is compromised | Zero permissions by default, sensitive prompts, anomaly detection, one-tap Unlink, revocation |
| T-47 | Device-limit evasion | Signed limit in lease, server count at enrollment, peer checks |
| T-48 | Roster flooding to exhaust the free tier | Per-account ceiling, per-day write cap, App Check |
| T-49 | User confusion ("linked" means "trusted") | Clear "Linked - no permissions" chip, first-link explanation, permission setup nudge |

Regression map: enrollment and roster changes run T-43 to T-47 and T-01, T-08.

## 8. Interaction with earlier rules

- **Disconnect** of an account-linked pair means **Unlink**: its keys are invalidated and auto-link for that pair is **suspended**. To link again, both devices show a **fresh approval prompt**; because the certificates already prove the account, a QR is not required unless the owner turned on strict mode (D-04 spirit kept).
- **Away / reconnect** behaves as in [02](02-connection-lifecycle-nicknames-templates.md).
- **Nicknames** stay local to each device ([02](02-connection-lifecycle-nicknames-templates.md)); the profile card is the account-synced, read-only part.
- **Privacy:** [14](14-privacy-security-amendments.md) data map gains the roster rows above.

## 9. Acceptance

Signing in on phone then laptop creates two separate profiles; both show the plan after a purchase on either; the laptop cannot link until the phone approves; after approval both see each other as **Linked** with zero permissions; enabling "view screen" on one device changes nothing on the others; a sixth Free device is refused with a clear message; removing a device revokes it; a stolen-password test without an approving device never links.

> **Implementation note (2026-10-18):** these roster, limit and auto-link rules are implemented in `shared/network` (built, untested) and checked in the reference model. See [23](23-implementation-status.md).

## 10. Decisions (round 4)

| ID | Decision | Recommended default |
|---|---|---|
| D-28 | Auto-link default | **On**, with a one-time explanation and an easy off switch |
| D-29 | Approval required for new devices | **Yes** (needed for safety) |
| D-30 | Safety ceiling for "unlimited" | 100 devices per account, owner-adjustable |
| D-31 | What the device limit counts | Devices in one network (account roster), not simultaneous sessions |

## Round 5 update (2026-10-18)

The 100-device ceiling in section 6 is the **default**; an Ultra Premium+ user can raise it with explicit biometric-confirmed permission up to an owner-set absolute cap (default 1000). Details and the per-system equivalents are in [22](22-all-systems-parity-plan.md). Decisions D-28, D-29 and D-31 are confirmed by the owner; D-30 is changed as described.

---

## Round 6 update (2026-10-18): Firebase keeps only accounts and premium

Owner rule: **in our Firebase there are only the user accounts, who took which premium, and when it ends.** Nothing about devices.

### What Firebase holds (final)

| Held in Firebase | Purpose |
|---|---|
| Account: email, uid, email-verified flag, created date, ban flag | Login |
| Plan: `planId`, `planUntil`, `status` | "Who has which premium and until when" |
| Payment records: transaction id, plan, amount, status, dates, invoice number | Payment history for the user and the owner |
| Plan catalogue (`plans`) | Owner's packs and prices |
| Owner's admin audit | Owner actions |
| Premium counters computed from the above (subscribers per plan, new, renewed, cancelled, refunded, revenue, ending soon) | Owner graphs |
| Remote Config values and notification topics | Owner switches and broadcasts |

**Not held by us:** devices, networks, public keys, membership certificates, profile cards, nicknames, permissions, IP addresses, push tokens, usage or ad telemetry. (Google's notification service keeps its own tokens; we do not copy them.)

### Where the device roster lives now

- **On the devices themselves.** Each device keeps the network's signed roster (profile cards and membership certificates) and synchronises it with the others whenever they are connected. A lost device is covered because every other device has a copy.
- The roster is signed by the user's own devices, so any tampering is detected.
- Each device still gets **its own profile** and the subscription applies to **all** of them through each device's own lease (G41-G43 unchanged).

### Joining without a server directory

1. The new device signs in (Firebase proves the account).
2. It then needs to meet **one existing device** of the account:
   - **Same network:** existing devices notice a join request automatically (matched by a short hash of the account id) and show the approval prompt. This is the "linked from the beginning" experience.
   - **Different networks:** through the owner's own hub or any path the devices already know, if one exists.
   - **Always available:** scan a **QR from an existing device** once (works anywhere, even offline).
3. An existing device approves with biometric and signs the membership certificate. After that the devices find each other automatically.
4. Approval prompts reach devices **over direct channels** (no per-device push tokens are stored by us). If the other device is not reachable, the prompt appears when it is next connected.

Honest consequence: **automatic linking across the internet needs a path** (hub or one QR). With no directory in the cloud, a brand-new device on mobile data cannot find a phone at home by itself.

### Device limits without a server count

The limit is a signed claim in each lease (`deviceLimit`) and is enforced by the **devices** (each counts its own roster; peers refuse a device above the limit). The server does **not** count devices.

Trade-off: one paid account shared by strangers on unconnected devices cannot be detected by the server. If the owner wants some protection later, an **optional seat counter of hashed ids with expiry** can be added (decision **D-34**, default **no**, because it is device-related data).

### Ultra Premium+ ceiling, final behaviour

- Plan card and settings show **"25+ (Unlimited)"**.
- Internally the app asks for permission at **101** devices.
- When the **101st device** tries to join, **every reachable approved device of the user gets a notification** ("A 101st device wants to join. Allow?"). The user approves **on their own device** with biometric. Choices: allow this one, allow up to 50 more, allow up to 100 more, or allow all until switched off.
- The consent is stored **only in the signed network settings on the devices**. **Firebase has no field for this number and the owner cannot change it.** The earlier idea of a Remote Config cap and a server-recorded ceiling is **removed**.
- Lower plans cannot raise their limits.

### Threat register change

T-44 now rests on the device-held roster and certificates (no server directory to attack). T-47 is enforced by lease claim and peers; the server count control is removed (see D-34).
