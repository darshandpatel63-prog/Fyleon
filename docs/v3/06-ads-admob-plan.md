# AdMob plan (G11, G26)

## 1. Facts (verified 2026-10-18)

- AdMob has **six** formats: **banner, interstitial, rewarded, rewarded interstitial, native, app open**.
- The Flutter ads plugin supports **Android and iOS only**. Web and desktop are not supported.

So "ads on every device" is **not possible with AdMob**: phones and tablets show ads; Windows, macOS, Linux, TV, watch and web do not. For those the plan is: no third-party ads; optional **house promotions** (the owner's own products, controlled by Remote Config); the revenue comes from Premium plans and from ads shown on the phone that usually controls them.

## 2. Hard rules (UI, safety and policy)

| Rule | Reason |
|---|---|
| **No ad inside a remote session** (viewer, toolbox, keyboard, touchpad, game controller while playing) | Accidental taps on an ad during remote control could click things on the other device; also ruins the experience |
| No ad on pairing/QR, permission prompts, security screens, payment screens | Trust and safety |
| No ad shown while camera, microphone, screen share, recording or a transfer is running | Resource and trust |
| Ads are never placed next to tappable controls without a safe gap | Accidental-click policy |
| Rewarded ads are always optional, with clear reward text | Policy |
| Test ads in debug and pre-release builds only; real ad IDs only in release | Account safety |
| Consent first: ad consent form where law requires; respect "no personalised ads" | Law and policy |
| Ad SDK code is isolated; **keys and security code live in the Rust core and never share memory with ad code** | Third-party code is untrusted |
| Frequency and pacing caps set by Remote Config | Owner control |
| The app is **not directed at children**; age rating and declarations set accordingly | Policy |

## 3. Where each format goes

| Format | Placement | When | Cap (starting values, remote-tunable) |
|---|---|---|---|
| **Banner** (anchored adaptive) | Bottom of **Home / device manager**, **Settings**, **Plans** screens only | While the screen is idle and visible | 1 per screen; hidden when keyboard or sheet is open |
| **Native** | One card in the device list ("Sponsored" label, styled like a tile but clearly marked), one in Settings and one in Transfers history | Between content, never between controls | 1 per list |
| **Interstitial** | After a session **ends**, after a transfer **finishes**, or when leaving a long settings flow | Natural break, session lasted 5 minutes or more | Max 1 per 15 minutes, max 4 per day; never on launch, exit, or back |
| **Rewarded** | Opt-in tiles: "Watch to unlock **Max quality for 30 min**", "**Extra device slot for 1 hour**", "**Premium theme for 24 hours**" | User taps | Max 5 per day |
| **Rewarded interstitial** | Before an optional heavy feature the user opened (for example "Record this session"), with a clear "Skip" first | User-initiated flow | Max 2 per day |
| **App open** | Cold start only, **never** when returning to an active session, never from a notification tap, never in setup | At least 4 hours since the last one | Max 2 per day |

Premium plans remove formats as shown in [05](05-plans-and-feature-split.md). Ads are fully off on Premium+ and Ultra Premium+.

## 4. Device and platform behaviour

| Device | Ads |
|---|---|
| Android phone/tablet | All six formats |
| iPhone/iPad | All six formats (tracking prompt and consent rules apply) |
| Windows, macOS, Linux | None. Optional house promotion card in Settings |
| Android TV, Fire TV | AdMob not planned (verify before any TV ads) |
| Wear OS, watchOS | None |
| Browser | Not applicable (no web app) |

## 5. Technical plan

| Item | Plan |
|---|---|
| Plugin | Official Google Mobile Ads plugin for Flutter, pinned version, reviewed |
| Wrapper | One `AdsService` with `canShow(placement)` checks: premium state, session state, caps, consent, remote switches |
| Preloading | Interstitial and rewarded preloaded; failure never blocks the app |
| Consent | Google's user messaging platform, shown after setup screen 11 |
| Kill switches | `ads_enabled`, per format, per placement, per platform in Remote Config |
| Revenue view | AdMob console for earnings; the in-app owner panel shows only counts (shown/clicked) from aggregated counters |
| Store forms | Declare advertising ID use, ads, data safety; update the privacy policy |
| App-ads.txt | Hosted on the developer website (needed for ad inventory verification) |

## 6. Why this does not hurt UI/UX

Ads live on calm screens only, take a fixed slot (no layout jump), follow the theme frame, are labelled, and disappear completely during work. The session surface remains clean, which is also what makes Premium worth buying.

## 7. Acceptance

A test matrix proves each placement obeys its rule: no ad in session, no ad while camera or mic is active, caps hold, premium hides the right formats, consent denied falls back to non-personalised or no ads, the app works with ads blocked or failing.
