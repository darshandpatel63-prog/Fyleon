# Locked requirements, round 2 (G1-G40)

Mandatory, in addition to F1-F30 in [../v2/01-requirements-locked.md](../v2/01-requirements-locked.md). Source: [00](00-owner-brief-round2-original.md).

Feasibility: **Full**, **Adapted** (workaround), **Limited** (only part is possible), **Needs decision** (owner must choose).

| ID | Requirement | Feasibility | Planned in |
|---|---|---|---|
| G1 | A device that switched off or restarted reconnects **by itself** when it is on again | Full | 02 |
| G2 | A connection ends **only** when the user disconnects it inside the app | Full | 02 |
| G3 | Every device has its own Disconnect; one option disconnects **all**; one option lets the user **select which** devices to disconnect | Full | 02 |
| G4 | Each device can be given a **nickname**, set on my own device only | Full | 02 |
| G5 | Each device also has its **profile name and device info** (type, model, OS) which others cannot change; only the nickname is editable | Full | 02 |
| G6 | Separate permissions per device; set a **common template first**, then edit any device freely | Full | 02 |
| G7 | Plan builds for every device even though only one Android phone exists for testing | Adapted | 11, 16 |
| G8 | The whole project is built and released **through GitHub workflows**; pick secure languages | Adapted | 11 |
| G9 | UI is number one: 3D raised buttons, original menu and buttons, many animations and themes | Full | 03 |
| G10 | Setup (onboarding) screens come first; contents decided by the planner | Full | 04 |
| G11 | AdMob with **all six** ad formats, placed so the UI/UX is not harmed | Limited (mobile only) | 06 |
| G12 | Plans **Premium, Premium+, Ultra Premium+** with a good feature split | Full | 05 |
| G13 | Premium code is fully written but **switched off** until the whole app is complete | Full | 05, 08 |
| G14 | Firebase login: Google account and email + password, **email verification required** | Full | 07 |
| G15 | Payments via Razorpay; user sees payment history; full details also stored in Firebase | Needs decision | 07 |
| G16 | Same account on another device gets the same subscription | Full | 07, 08 |
| G17 | Anti-bypass lock with 3-4 layers: number key, biometric, equations plus biometric, pattern key | Adapted | 08 |
| G18 | The lock opens only for the paying account and device, closes automatically at expiry, cannot be duplicated | Adapted (cannot be unbreakable) | 08 |
| G19 | New device sign-in re-opens the lock, with a **timer**, never permanently | Full | 07, 08 |
| G20 | Device-to-device data stays safe from hackers (same strength as round 1) | Defence in depth | 14, ../v2/12 |
| G21 | Owner controls packs, prices and new packs from Firebase | Full | 09 |
| G22 | Owner sees graphs and all needed details in Firebase | Adapted | 09 |
| G23 | Everything fits the **Firebase free tier**; store as little user data as possible | Needs decision (Functions need Blaze) | 07, 09 |
| G24 | Owner sends general update notifications to all apps through Firebase | Full | 09 |
| G25 | More owner controls added by the planner | Full | 09 |
| G26 | Decide where each ad goes so all ads work and UI/UX stays good | Full | 06 |
| G27 | Strong licence; the idea and code must not be copied even if the repo is public by mistake | Limited (law cannot stop copying alone) | 13 |
| G28 | Not a web app | Full | 11, 13 |
| G29 | Add the developer website link in developer info | Full | 15 |
| G30 | Choose an original name nobody has used | Needs decision | 13 |
| G31 | Use all installed skills (secure app builder, dev builder) | Full | README |
| G32 | New feature: **game controller** on every device | Adapted | 10 |
| G33 | Customizable buttons and layouts for the controller | Full | 10 |
| G34 | Phone as controller while the game screen is on the computer | Full | 10 |
| G35 | Works for mobile-style battle-royale games on the computer (joystick, run, gun buttons, jump) | Adapted | 10 |
| G36 | Controller works for every device pair, not only phone to laptop | Adapted | 10 |
| G37 | Deliver the **full updated repo zip** now | Full | handover |
| G38 | Deliver **one workflow file** that unpacks an uploaded zip into place, updates existing files, then deletes the zip | Full | 12 |
| G39 | **No other workflow** until the next month | Full | 11, 12 |
| G40 | `HANDOVER.md` and copy-paste project instructions | Full | ../../HANDOVER.md, 17 |

## Interpretation notes

| # | Owner wording | Interpretation | Where to change |
|---|---|---|---|
| B1 | "disconnect karva matte app mathi j" | Only an explicit user action ends a connection. A device powering off is a pause, not a disconnect | 02 |
| B2 | "key aapana firebase pase hase" | The server side of the lock is a **lease signer** (Firebase plus a small function) that releases time-limited key material only after a verified payment | 08 |
| B3 | "fingerprint and eyeris" | Strong biometric checks in two separate steps. Android and iOS do not let an app force iris or fingerprint specifically | 08 |
| B4 | "key aanu back aavi jase" | Key material is a **lease**: it expires and is destroyed on the device; the server holds the master | 08 |
| B5 | "limit reset thase" (GitHub storage) | Actions **minutes** reset monthly; **storage** does **not** reset (see 11). The plan therefore deletes artifacts instead of waiting | 11 |
| B6 | "ads darek device ma" | AdMob works on Android and iOS only. Other devices get no ads, or own house promotions | 06 |
| B7 | "idea chori na kare" | A licence protects the **code and written material**, not a bare idea. Real protection is a private repo plus the licence plus trademark | 13 |

---

## Round 4 additions (2026-10-18)

| ID | Requirement | Feasibility | Planned in |
|---|---|---|---|
| G41 | Signing in on a device creates that **device's own profile** under the account, even without a subscription | Full | 21 |
| G42 | The same account on another device creates another **separate** profile | Full | 21 |
| G43 | A subscription belongs to the **account** and applies to every device signed in with it | Full | 07, 08, 21 |
| G44 | Devices signed in with the same account **link automatically**, with **all permissions off**; the owner enables permissions separately per device | Full (with approval of new devices for safety) | 21 |
| G45 | Device limits: **Free 5, Premium 11, Premium+ 18, Ultra Premium+ unlimited (25+)** | Adapted (unlimited has a safety ceiling) | 05, 21 |
| G46 | The Free plan must be good enough that people download and use the app | Full | 05 (Round 4 matrix) |
| G47 | **Pause coding**: finish the plan first; code starts only when the owner says so | Full | HANDOVER |

Interpretation: "connected from the beginning" means **Linked** (authenticated, zero permissions, visible in the device list), not a live session with data flowing.

## Round 5 additions (2026-10-18)

| ID | Requirement | Feasibility | Planned in |
|---|---|---|---|
| G48 | The 100-device ceiling of the unlimited plan stays the default but the **user can allow more** with explicit permission | Full (Ultra only) | 22 |
| G49 | The product is built for **every type of system and device**, not only Android; each system gets its own equivalents (signing, keys, sign-in, approval, store) | Adapted | 22 |
| G50 | Where documents mention Android examples, the equivalent for other systems must be stated | Full | 22 |

## Round 6 additions (2026-10-18)

| ID | Requirement | Feasibility | Planned in |
|---|---|---|---|
| G51 | Firebase holds **only accounts, who took which premium, and when it ends** (plus payment records, owner catalogue and counters); nothing about devices | Full | 21 (Round 6), 07, 14 |
| G52 | Ultra Premium+ shows **"25+ (Unlimited)"**; internal default 100 | Full | 21, 05 |
| G53 | At the **101st device**, the user is notified and gives permission **from their own device**; **no number-changing option in Firebase** | Full | 21 |
| G54 | Old text that mentioned only phone and laptop is updated to **all devices** | Full | README, BLUEPRINT s2-s5 |
| G55 | Deliver the **whole updated zip**; coding starts only after the owner applies it and says **Start** | Full | HANDOVER |


## Round 7 additions (2026-10-29)

| ID | Requirement | Feasibility | Planned in |
|---|---|---|---|
| G56 | When a phone or tablet is connected to a computer or laptop, the **computer's mouse and keyboard also control the phone or tablet**, even though the phone is not physically attached to them (works over our secure session) | Adapted (needs the phone-side control path of `docs/v2/02`, user-enabled; iPhone and iPad cannot be controlled from outside) | 27 |
| G57 | **Play games on the phone with the computer's mouse and keyboard** (key-to-touch mapping, mouse look, per-game profiles) | Limited (works for touch games where the phone-side control path is fast enough; fair-play and game-rule limits apply) | 27, 10 |
| G58 | Continue from the last finished task (QR-secret pairing handshake, lockfile support) and add the new feature to the feature list; no APK or other build until the full release app for all devices | Full | HANDOVER, 16, 26 |

G56 and G57 extend F18 and the "PC keyboard/mouse to Phone/tablet/TV" row of `docs/v2/08`, and the "Reverse" mode of `docs/v3/10`. Details, limits and open decisions are in [27](27-pc-input-to-phone-and-game-keymap.md).
