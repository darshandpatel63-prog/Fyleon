# 13 — AdMob: છ ads, UX પહેલા, માપી શકાય તેવી કમાણી (Batch 7b/7c)
Covers: spec 03, T-34..T-38 | સ્થિતિ: નિયમો+logic **tested** ✅ (sandbox); Flutter ભાગ **built, untested**

## એક નજરે
| Format | કેવી રીતે વાપરવું | UX નો નિયમ |
|---|---|---|
| **Banner** | **હંમેશા ચાલુ**: app shell ના તળિયે (બધા tab પર સ્થિર) | જગ્યા ત્યારે જ લે જ્યારે ad લોડ થાય, નરમ animation; keyboard ખુલ્લું હોય, Map tab, કે બાળક હોય તો છુપાય; app શરૂ થતા થોડી વાર નકારાય તો આપમેળે ફરી પ્રયત્ન |
| **Native** | Suvichar feed માં દર **10** item પછી એક કાર્ડ (11+ item હોય તો) | પહેલા/છેલ્લા item તરીકે નહીં; લોડ થયા પછી જ જગ્યા લે |
| **Interstitial** | કામ પૂરું થયાની શાંત ક્ષણે: **Shopping list માં "Clear ticked" પછી** (1.5 સેકન્ડ રાહ, વપરાશકર્તા ત્યાં જ હોય તો) | ફક્ત `AdContext.naturalPause`; પહેલા 24 કલાક નહીં; 2 ads વચ્ચે ≥ 3 મિનિટ; દિવસમાં ≤ 4 |
| **Rewarded Interstitial** | કામ પૂરું થયે, *પહેલા intro* | AdMob ની શરત: reward સ્પષ્ટ + Skip બટન + સમય. Intro વગર ક્યારેય નહીં; ad તૈયાર ન હોય તો intro પણ નહીં |
| **Rewarded** | **થીમ ખોલવા**: Settings માં "જાહેરાત જુઓ" બટન | પોતે શરૂ કરે; ક્યારેય જબરદસ્તી નહીં; થીમ ફક્ત `rewardEarned` સાચું હોય ત્યારે ખુલે |
| **App Open** | લાંબા સમય પછી app પર પાછા ફરતા | cold start પર નહીં; ≥ 15 મિનિટ દૂર રહ્યા પછી; 4 કલાકે એક, દિવસમાં ≤ 2; ≥ 3 વાર app વાપર્યા પછી; notification થી ખૂલે કે ad tap કરીને આવે તો નહીં |
| બધા માટે | | **બાળકો: શૂન્ય** (SDK, consent, request કશું નહીં); call/SOS/composing/map/parental/security screen પર નહીં; Premium માં ઓછા, ProMax માં નહીં |

બધા નંબર એક જગ્યાએ: `lib/engines/ad_cap/ad_ux_rules.dart`. બદલો તો tests બતાવે શું ખસ્યું.

## કમાણી અને UX વચ્ચે સમતોલન (D-067, D-069)
- કમાણી **નિયમિત, નમ્ર** ads થી (banner, native, રાજી-ખુશીથી જોયેલી rewarded) + દિવસના થોડા full-screen ads શાંત ક્ષણે. વધુ ads = વધુ કમાણી નહીં: લોકો app છોડી દે.
- **Content rating = PG** (માપસર). `--dart-define=TUVIBOO_ADS_RATING=g|pg|t|ma`. G = ખૂબ ઓછી કમાણી, T/MA = ઓછા family-friendly ads. આ તમારો નિર્ણય, કોઈ પણ સમયે બદલી શકાય.
- **માપણી:** `ads.metrics.snapshot()` = દિવસ+format પ્રમાણે shown/impression/click/denied/loadFailed + SDK નો *અંદાજિત* revenue (`onPaidEvent`). ગોપનીય: સભ્ય id નહીં, માત્ર ગણતરી. **સાચી કમાણી = AdMob console.** (હજી ફક્ત memory માં; drift સાથે persist થશે; બતાવવા માટે owner/debug screen હજી નથી.)
- ક્યાં કેટલું denied થાય છે (`denied.dailyLimit`, `denied.notNaturalPause`...) તે પણ metrics માં → UX નિયમ ઢીલા/કડક કરવાનો આધાર.

## થીમ ઇનામ (D-071) — Rewarded ad નું ઇનામ
- **6 થીમ:** 2 મફત (Tuvi Blue, Leaf Green) + **4 ad થી ખુલે** (Mango Sunrise, Ocean Breeze, Lavender Dream, Rose Blossom).
- **પુખ્ત** "જાહેરાત જુઓ" દબાવે → જાહેરાત પૂરી જોયા પછી થીમ **1 મહિનો (30 દિવસ)** ખુલે અને તરત લાગુ થાય (D-074: 7 દિવસ નહીં, કાયમી નહીં). ખુલ્લી હોય ત્યારે ફરી જુએ તો **ફરી પૂરા 30 દિવસ** (જમા થતા નથી, એટલે કાયમી ક્યારેય નહીં બને).
- ખુલેલી થીમ **આખા પરિવાર માટે** (બાળક વાપરી શકે), પણ **બાળકને ક્યારેય ad બટન નહીં**: "મોટાને કહો".
- **Ads બંધ હોય** (Founders Beta, અથવા Windows/Linux) → **બધી થીમ ખુલ્લી**. જે ઇનામ કમાઈ ન શકાય તેમાં કોઈને અટકાવવા નહીં.
- 30 દિવસ પૂરા થાય તો થીમ **આપમેળે મૂળ થીમ** પર પાછી (screen ક્યારેય તૂટે નહીં). ખુલેલી થીમ પર "N દિવસ બાકી" દેખાય.
- સમય બદલવા: `ThemeUnlockService.unlockDays` (હમણાં 30). "1 મહિનો" = નક્કી 30 દિવસ (કેલેન્ડર મહિના લંબાઈમાં જુદા). ✅ **નિર્ણય થયો (user): 1 મહિનો**.
- Rewarded Interstitial નું ઇનામ: હજી કોઈ screen માં નથી (કોડ તૈયાર).

## જોડાણ: શું જોડાયું, શું નહીં
| જગ્યા | સ્થિતિ |
|---|---|
| Banner: `AppShell(adBannerBuilder: shellBannerBuilder(...))` | ✅ કોડ જોડ્યો (optional); **app માં `AdsScope`+builder મૂકવું બાકી (bootstrap નથી)** |
| Native: Suvichar feed (`withNativeAds`) | ✅ જોડ્યું (`AdsScope` હોય ત્યારે) |
| Interstitial: Shopping "Clear ticked" | ✅ જોડ્યું (`AdsScope` હોય ત્યારે) |
| થીમ: `SettingsPage(themeSection: ThemePickerCard(...))`, `TuviTheme.light(seedArgb:)` | ✅ જોડ્યું (optional) |
| App Open: `AppAdsLifecycle` | તૈયાર, app ઉપર મૂકવાનું બાકી |
| Rewarded Interstitial: `offerRewardedInterstitial` | તૈયાર, કોઈ screen માં નથી (ઇનામ નક્કી થયે) |
| બીજા Interstitial પળો (poll પછી વગેરે) | **નથી** (મતદાન જેવી ક્રિયા પછી ad = ભાગીદારી ઘટે; તમારી પરવાનગી પછી) |
> બધા નવા parameters **optional** (null = જૂનું વર્તન), એટલે જૂના screens/tests બદલાતા નથી. `AdsScope` ન હોય તો કોઈ ad નહીં.

## ફાઇલો
- નિયમો (pure Dart, tested): `lib/engines/ad_cap/` (`ads_config`, `ad_cap_engine`, `ad_ux_rules`), `lib/application/` (`ads_service` + `ads_service_flows`, `ad_ux_guard`, `ad_metrics`, `ad_sdk_state`, `ads_audience`), `lib/core/contracts/ads_contracts.dart`, `lib/app/ads_environment.dart`
- થીમ/ઇનામ (pure Dart, tested): `lib/domain/themes/theme_catalog.dart`, `lib/application/theme_unlock_service.dart`, `ad_moments.dart`, `ad_retry.dart`
- Flutter ભાગ: `lib/core/platform/admob/` (`admob_gateway`, `admob_full_screen`, `ump_consent_gate`), `lib/ui/components/` (`ad_banner_slot`, `ad_native_slot`, `native_ad_feed`, `ads_scope`, `theme_picker_card`, `rewarded_prompt`, `app_ads_lifecycle`)
- Strings: `lib/ui/strings.dart` + `lib/l10n/*.arb` (en/gu/hi: `adLabel`, `adReward*`) — ગુજરાતી/હિન્દી **માનવ સમીક્ષા** જોઈએ
- Android: `scripts/patch_android_admob.py`

## Mode (D-061/D-062)
`TUVIBOO_ADS` | debug build | release build
---|---|---
(ખાલી) | **test ads** | **બંધ** (Founders Beta, D-028)
`off` | બંધ | બંધ
`test` | test ads | test ads
`live` | test ads (live ક્યારેય નહીં) | live — ફક્ત જો ≥1 ID આપ્યો અને કોઈ Google sample ID નહીં (ખાલી ID = તે format બંધ); નહીંતર બંધ
બીજું કંઈ | બંધ | બંધ

Live IDs: `TUVIBOO_ADMOB_BANNER, _NATIVE, _INTERSTITIAL, _REWARDED, _REWARDED_INTERSTITIAL, _APP_OPEN`. કારણ: debug માં પોતાની live ad tap = account ban.

## ચલાવવાની રીત (test ads, છએ)
```
flutter run                                   # debug = test ads (છએ format)
flutter run --dart-define=TUVIBOO_ADS=test    # release/profile માં પણ test ads
```
દરેક ad પર "Test Ad" લખેલું. Tap કરવું સલામત. Google ના સત્તાવાર sample IDs: ads_config.dart.
⚠️ Interstitial/RI/App Open પર નિયમો (પહેલા 24 કલાક નહીં, 3 મિનિટ gap...) તમારા **test** માં પણ લાગુ પડે. ઝડપી ચકાસણી માટે `AdUxRules` ના નંબર અસ્થાયી ઘટાડી શકાય (ફક્ત test માં).

## ⚠️ AdMob App ID ન હોય તો app crash (તમારી બીજી app નો પ્રશ્ન)
સત્તાવાર AdMob docs: `AndroidManifest.xml` માં `com.google.android.gms.ads.APPLICATION_ID` ન હોય તો **app launch પર જ crash** (native બાજુ, Dart પહેલા, એટલે Flutter console માં error નથી).
- જોવાની રીત: `adb logcat | grep -iE "ads|AndroidRuntime|APPLICATION_ID"`
- ઉકેલ: `<application>` માં `<meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="ca-app-pub-XXXXXXXXXXXXXXXX~YYYYYYYYYY"/>`. પહેલા Google નો test App ID `ca-app-pub-3940256099942544~3347511713` થી ચકાસો.
- App ID `~` વાળો, ad unit ID `/` વાળો; ભેળવશો નહીં.
- અમારી app: `python3 scripts/patch_android_admob.py` / `--check` / release માં `--check --require-live`.
- ⚠️ તમારો બીજી app નો કોડ મેં જોયો નથી; આ **સંભવિત** કારણ છે. logcat ની લીટી મોકલશો તો ચોક્કસ કહી શકું.

## Live ચાલુ કરતા પહેલાની યાદી (તમારે કરવાનું)
1. AdMob માં **Tuviboo નવી app** નોંધો → App ID + છ ad unit ID (banner, native, interstitial, rewarded, rewarded interstitial, app open).
2. `patch_android_admob.py --app-id …`, release માં `--check --require-live`.
3. Play Console: Target audience, **Ads declaration**, Data safety (Advertising ID).
4. કાયદાકીય/policy સમીક્ષા (નીચે). Founders Beta પછી જ `TUVIBOO_ADS=live`.

## સાચું જોખમ અને ખુલ્લા પ્રશ્નો
- **T-34 બાળકો/કાયદો:** બાળકને ક્યારેય ad નથી, પણ Google Play *Families* નીતિ, ભારતનો DPDP કાયદો અને UMP **ચકાસ્યા નથી**; હું વકીલ નથી. Live પહેલા સમીક્ષા.
- **AdMob નીતિ ભંગ → account ban:** અમે Google ના લેખિત નિયમો પાળ્યા (RI intro, App Open પાછા ફરતા, test ads) પણ AdMob ની સંપૂર્ણ policy યાદી **વાંચી નથી**. Live પહેલા AdMob policy center વાંચવું.
- **T-35** પોતાની live ad tap: debug માં live ક્યારેય નહીં (tested). **T-36** Advertising ID/IP Google ને (ફક્ત consent આપનાર પુખ્ત). **T-37** manifest ID ગુમ → crash (script).
- AD_ID permission: SDK ની manifest માંથી merge થાય છે (**ચકાસ્યું નથી**).
- Native: Google ની **medium** template (મોટું કાર્ડ, sizes સત્તાવાર example માંથી). Small template ની સાઇઝ ચકાસી નથી → પછી.
- થીમના નામ gu/hi માં (દા.ત. "કેરી સવાર") **માનવ સમીક્ષા** જોઈએ.
- `google_mobile_ads` 9.1.0: Flutter ≥ 3.38.1, Android minSdk 24, play-services-ads 25.4.0, UMP 4.0.0; transitive `webview_flutter*` — **build માં ચકાસવું**.
- Windows/Linux/macOS: AdMob નથી → ત્યાં ads નહીં.

## ચકાસણી (પ્રામાણિક)
- ✅ real Dart માં **વર્તન tested**: config 16, service+formats+metrics ~75, strings 3. Mutation checks (UX નિયમ તોડ્યા: grace, gap, natural pause, intro, cold start, min background, click-suppress, plan): બધા પકડાયા.
- ✅ Gateway/UMP `dart analyze`: **સત્તાવાર 9.1.0 signatures** ના stub સામે 0 issues. `admob_full_screen.dart` પણ.
- ❌ Flutter સાથે compile નહીં. **સાત widgets/screens** (`ad_banner_slot`, `ad_native_slot`, `native_ad_feed`, `ads_scope`, `theme_picker_card`, `rewarded_prompt`, `app_ads_lifecycle`) અને 5 બદલાયેલા screens (shell, settings, suvichar, shopping, tokens) ક્યારેય analyze/compile/ચલાવ્યા નથી. Android/iOS પર ચાલ્યું નથી. UX (દેખાવ, animation) આંખે જોયો નથી.
