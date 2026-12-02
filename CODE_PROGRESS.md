# CODE PROGRESS — Tuviboo (કોડ કેટલો લખાયો)
Update: 2026-10-23 | Batch 7a (Crypto+સહી) + 7b (AdMob, T-30, SecureSyncStack) | Batch 1 (Foundation+Engines) + Batch 2 (Domain+UI) + Batch 3 (Services+Screens) + Batch 4 (Sync+more services+screens) + Batch 5 (સુવિચાર + Icons) + Batch 6 (Files/Notifications/Calls/Household) | **pure-Dart ભાગ sandbox માં analyze+test થયો (D-059); Flutter/UI ભાગ નહીં**

## ચકાસણી (પ્રામાણિક) — 2026-10-22
| તપાસ | સ્થિતિ |
|---|---|
| Syntax (tree-sitter Dart) | ✅ `python3 scripts/dart_syntax_check.py` |
| `dart analyze` (lib/core, domain, engines, data, application, app) | ✅ **0 error, 0 warning**, 9 નાની lint info (Dart 3.13.6). *સુધારો:* પહેલા 1 warning (unused import) મેં ગણ્યો ન હતો; હવે દૂર કર્યો |
| Unit tests (sandbox, shim) | ✅ **401 પાસ, 0 નિષ્ફળ**, ⏭ 1 file Flutter માંગે છે (`call_notify_misc_test`) |
| Flutter UI (`lib/ui`, widget tests) | ❌ ચકાસ્યું નથી (Flutter SDK નથી) |
| Android/Windows/Linux પર | ❌ ચાલ્યું નથી → "built, untested" |
→ ચલાવવાની રીત: `scripts/sandbox_verify/README.md`. shim અધિકૃત `flutter_test` નથી; અંતિમ સત્ય = GitHub Actions.

**નોટિફિકેશન (ઉકેલાયું, D-060):** engine low priority = silent deliver, quiet hours માં held; engine અને service બંને tests સુધાર્યા. `call_notify_misc_test` Flutter વગર ચાલતો નથી, તેના બે નિયમ સીધા script થી ચકાસ્યા.

## શું લખાયું (Batch 1)
| ભાગ | Files | કામ |
|---|---|---|
| core/time | hlc.dart | Hybrid Logical Clock |
| core/sync | op.dart, version_vector.dart | op-log મોડેલ, anti-entropy |
| core/sync/crdt | lww_register, or_set, pn_counter, append_log | merge થતા data પ્રકારો |
| core/media | video_tier.dart | 144p→4K ladder, Free/Premium gating |
| core/power | power_policy.dart | Eco/Balanced/Max |
| core/identity | family_id.dart | family નામ + 4-અક્ષર ID |
| core/contracts | contracts.dart | બધા module ના interfaces (Logger, KeyStore, Crypto, Mesh, OpStore, FirebaseGateway, Settings, PermissionGate) |
| engines/vote | vote_engine, head_engine | polls, voting, મુખ્ય(Head) ચૂંટણી, અવિશ્વાસ |
| engines/ad_cap | ad_cap_engine | ads cap, બાળકોનો quota વહેંચણી, placement નિયમો |
| engines/call_quality | call_quality_engine | quality પસંદગી + hysteresis |
| engines/notify | notify_engine | priority, quiet hours, dedupe |
| engines/rank | rank_engine | points + daily caps |
| ui/tokens | tuvi_tokens.dart | રંગ, radii, motion, theme |
| test/ | 3 files (~70 tests) | ઉપરના બધા માટે |
| config | pubspec.yaml, analysis_options.yaml, .gitignore | |
| scripts | dart_syntax_check.py | syntax + ઘર-નિયમો (દરેક zip પહેલા ચલાવવું) |

## Batch 2 (domain + UI foundation) — નવું
| ભાગ | Files | કામ |
|---|---|---|
| domain/family | role, member, family | roles (Head/Co-head/Adult/Teen/Little One), validate (એક જ Head), adultIds |
| domain/chat | message | ChatMessage (deleted = text ગાયબ), ChatTheme |
| domain/polls | poll | Poll → PollSpec, "main decision" label |
| domain/tasks | task_item | કામ/વચન, overdue |
| domain/status | status_post | audience + 24 કલાક expiry |
| domain/location | location_share | consent (temporary/continuous), **freshness live/recent/stale**, canViewLocation |
| domain/kids | child_profile | contacts allow-list, daily limit |
| ui/motion | motion_scope | Eco/reduced-motion માટે animation scale |
| ui/components | tuvi_button, tuvi_card, pop_in, chat_bubble, mascot | cute components (ફક્ત Flutter core, નવું package નહીં) |
| l10n | app_en/gu/hi.arb (+README) | ~35 શબ્દો, 3 ભાષા. ⚠️ અનુવાદ માનવ review માગે |
| test | domain_test, ui_widgets_test | ~35 વધુ tests |
કુલ: lib 33 files (2779 લીટી) + tests 6 files (1203 લીટી).

## Batch 3 (repositories + services + screens) — નવું
| ભાગ | Files | કામ |
|---|---|---|
| domain | join_request, election, chat, repositories | join request, ચૂંટણી સ્થિતિ, chat, repository interfaces |
| data/in_memory | in_memory_repositories, in_memory_op_store | 7 repositories + op-log (ટેસ્ટ/પ્રથમ run માટે) |
| application | op_emitter, service_error | id/op બનાવવું, ભૂલ પ્રકારો |
| application | family_service | પરિવાર બનાવવો, join request, approve/decline, roles, remove/leave, headship transfer |
| application | chat_service | chat/સંદેશ, edit/delete (ફક્ત sender), **Little One allow-list નિયમ** |
| application | poll_service | poll બનાવવો, vote, result, **main decision** |
| application | election_service | Head ચૂંટણી (majority/consent), tie→round 2, finalize |
| application | location_service | consent (owner/parent), revoke, fix, **visibleFixes + freshness** |
| ui | strings.dart | અસ્થાયી en/gu/hi શબ્દો (ARB ની નકલ, પછી બદલાશે) |
| ui/screens | members_page, chat_thread_page, poll_page, app_shell | પહેલી cute screens |
| test | application ×3, ui/screens | service નિયમો + widget ટેસ્ટ |

**નિયમો જે code માં લૉક:** બાળક ફક્ત માતા-પિતા/allow-list સાથે chat · સંદેશ ફક્ત sender edit/delete · મુખ્ય=ફક્ત ચૂંટણીથી · Minors approve/vote-election નહીં · location ફક્ત consent થી, fixes op-log માં નહીં.

કુલ: lib $(find lib -name '*.dart' | wc -l) files ($(find lib -name '*.dart' | xargs cat | wc -l) લીટી) + tests $(find test -name '*.dart' | wc -l) files ($(find test -name '*.dart' | xargs cat | wc -l) લીટી, ~123 tests).

## Batch 4 (sync + બાકી services + વધુ screens) — નવું
| ભાગ | Files | કામ |
|---|---|---|
| core/sync | sync_messages, sync_service, op_projector | ફોન વચ્ચે op-log sync: hello/ops, chunk, dedupe, drift-reject, malformed-ignore |
| application | chat_poll_projector | આવેલા ops → chat/message/poll/ballot state (idempotent, ક્રમ ઊંધો હોય તો પણ ચાલે) |
| application | status_service, task_service | Status (audience+24h), કામ/વચન (overdue) |
| application | child_profile_service | Little One setup: allow-list, daily limit (ફક્ત parent બદલે) |
| application | no_confidence_service | અવિશ્વાસ: 2/3 adults (Head vote નહીં) + 7 દિવસ → નવી ચૂંટણી (જૂનો Head candidate નહીં) |
| application | bridge_service (+BridgeGuard) | Family Bridge પાયો; **ફક્ત bridge entities બહાર જઈ શકે** |
| domain | no_confidence, bridge_link | મોડેલ + 4 નવી repositories |
| ui/screens | home, settings, status, location_sharing | Home (Tuvi greeting), Settings (power/ભાષા/reduced motion), Status, "મારું location કોણ જુએ" |
| test | 5 નવી test files, test/support/fake_mesh | sync converge/chunk/idempotent, projector (reverse order), no-confidence→election, bridge, UI |

**ચકાસણીમાં પકડાયેલી ભૂલ (syntax gate):** એક string માં apostrophe થી string તૂટતી હતી → સુધારી.

⚠️ **જાણીતી ઊણપ (સુરક્ષા):** `SyncService` માં op ની **signature ચકાસણી નથી** (`AcceptAllOpVerifier` ફક્ત ટેસ્ટ માટે). Crypto adapter આવ્યા પહેલા **mesh ચાલુ ન કરવું** (threat T-01/T-02, D-041).

કુલ: lib 66 files (6787 લીટી) + tests 15 files (3111 લીટી, ~155 tests).

## Batch 5 (રોજનો સુવિચાર + બધા icons) — નવું
| ભાગ | Files | કામ |
|---|---|---|
| domain/suvichar | suvichar.dart | `Suvichaar`, `DateKey` (તારીખ/દિવસ-નંબર), બે ચેનલ (પરિવાર/બાળકો) |
| engines/suvichar | suvichar_picker | **રોજનો સુવિચાર પસંદ**: તારીખવાળો જીતે, નહીંતર pool માં ફરતો; બધા ફોનમાં સરખો |
| application | suvichar_service | ઉમેરો/બદલો/કાઢો + નિયમો; `todayFor` (બાળકોને બંને); નામ દેખાય |
| application | suvichar_projector | sync (છેલ્લું લખાણ જીતે, કાઢેલું પાછું ન આવે) |
| ui | suvichar_card, kids_home_page, suvichar_page, home_page(topCard) | Home પર કાર્ડ, **બાળકની screen**, ઉમેરવાની screen |
| ui | app_icons.dart | બધા icon paths + `NotificationIcons` (category → badge/glyph/Android drawable) |
| assets | `assets/icons/*` (67 icons) | navigation 11, features 29 (12 નવા), file types 9, notifications 18 (+mono) |
| assets | `assets/branding/*` | user નો app icon, ગોળ version, Android આકારો (ગોળ/squircle/…) |
| platform icons | android/, windows/, linux/, macos/, ios/ | adaptive+themed+legacy+Play, ico+MSIX tiles, hicolor+.desktop, Apple sets |
| scripts | gen_icons, gen_notification_icons, gen_inapp_icons, icon_render, gen_feature_map | બધું ફરી બનાવી શકાય |
| test | suvichar_test, suvichar_ui_test, app_icons_test | નિયમો + icons ગુમ ન થાય તેની ચકાસણી |

**સુવિચાર નિયમો (લૉક):** પરિવાર ચેનલ = કોઈ પણ (નાના બાળક સિવાય) · બાળકોની ચેનલ = ફક્ત મોટા · બાળકોને બંને દેખાય, પણ નાના બાળકને પરિવારનો ફક્ત મોટાઓનો · આપનારનું નામ કાયમ · બીજાએ બદલ્યું તો "edited by".

કુલ: lib 74 files (7911 લીટી) + tests 18 files (3678 લીટી, ~182 tests).

## Batch 6 (Files, Notifications, Calls, Household) — નવું
| ભાગ | Files | કામ |
|---|---|---|
| core/mesh | mesh_router | એક જોડાણ પર channels (sync/files/calls) |
| domain/files | shared_file, contact_card | ફાઇલ નિયમો, safe નામ, chunk ગણતરી, progress; vCard |
| core/files, application | file_wire, file_transfer_engine | chunked, **resumable**, hash-ચકાસણી, retry, cancel |
| application | file_share_service | ફાઇલ/contact જાહેર કરવા; કદ/નામ/hash/જોખમી/બાળક નિયમો |
| core/contracts | storage_contracts, notification_contracts, call_media | ChunkStore, Hasher, NotificationSink, CallMedia |
| domain+application | notifications, notification_service | inbox, quiet hours (held), mentions, preview privacy |
| domain/calls, core/calls | call.dart, call_signal | state machine, signaling codec |
| application | call_service | ring/accept/decline/busy/timeout, બાળક નિયમ, quality |
| domain/household | shopping_item, calendar_event, birthday | શોપિંગ, repeat events, જન્મદિવસ |
| application | shopping_service, event_service(+Birthday) | નિયમો + expansion |
| ui/screens | notification_inbox, shopping_list, upcoming | 3 નવી screens |
| test | notification, calls, household, files, mesh_router, screens | ~90 નવા tests |
| docs | specs/11, FEATURE_STATUS | નિયમો અને કયું લખાયું |

કુલ: lib 96 files (10918 લીટી) + tests 27 files (5198 લીટી, ~249 tests).

## Batch 7a (Crypto + Op સહી) — નવું (2026-10-22)
| ફાઇલ | કામ |
|---|---|
| `lib/core/crypto/package_crypto_service.dart` | Ed25519 + XChaCha20-Poly1305 (`cryptography` 2.9.0, D-054) |
| `lib/core/crypto/ed25519_checks.dart` | small-order/S≥L નકાર (D-055, real run માં શોધાયું) |
| `lib/core/crypto/sha256_hasher.dart` | SHA-256 `Hasher` |
| `lib/core/crypto/op_canonical.dart` | canonical bytes (D-056) |
| `lib/core/crypto/op_signing.dart`, `device_key_directory.dart` | સહી, fail-closed verifier, key directory |
| `lib/core/sync/sync_service.dart` | `verifier` ફરજિયાત (D-057); AcceptAll `test/support` માં |
| `lib/application/op_emitter.dart` | optional `signer` |
| tests | 67 નવા (crypto 22, canonical 14, signing 17, revocation 6, signed sync 5, guard 3) |
| docs | `specs/12`, THREAT T-30..T-33, KEY_REGISTER, SUPPLY_CHAIN, D-054..D-059 |
| tools | `scripts/sandbox_verify/` |

## Batch 7b (AdMob + T-30 + SecureSyncStack) — નવું (2026-10-23)
| ફાઇલ | કામ |
|---|---|
| `lib/engines/ad_cap/ads_config.dart` | mode/ID નિયમો, Google test IDs, live guard (D-061/62) |
| `lib/application/ads_service.dart` | AdsService: eligibility, consent, lazy init, caps, rewarded; `FamilyAdAudience` |
| `lib/core/contracts/ads_contracts.dart` | AdsGateway / AdConsentGate / AdUsageStore |
| `lib/core/platform/admob/*` | AdMobGateway, UMP gate (**Flutter, untested; stub સામે type-check ✅**) |
| `lib/ui/components/ad_banner_slot.dart` | banner widget (**Flutter, analyze પણ નથી**) |
| `scripts/patch_android_admob.py` | manifest App ID ઉમેરો/ચકાસો; scaffold workflow માં step |
| `lib/application/op_authorizer.dart`, `authorizing_projector.dart` | T-30 (D-065) |
| `lib/app/secure_sync_stack.dart` | સહી+verifier+authorizer+sync જોડાણ (D-066) |
| `lib/engines/notify/notify_engine.dart` | low priority silent (D-060) |
| tests | +75 નવા (ads 40, authorizer 27, stack 5, guard 1, notification 1…) |
| docs | `specs/13_ADMOB.md`, D-060..D-066, T-30/T-34..T-37, DATA_MAP, SUPPLY_CHAIN |

## Batch 7c (AdMob છ ads + UX રક્ષણ + માપણી) — નવું (2026-10-24)
| ફાઇલ | કામ |
|---|---|
| `lib/engines/ad_cap/ad_ux_rules.dart`, `lib/application/ad_ux_guard.dart` | UX મર્યાદાઓ (D-067) |
| `lib/application/ads_service.dart` + `ads_service_flows.dart`, `ads_audience.dart`, `ad_sdk_state.dart` | છ formats, RI intro, App Open, isReady |
| `lib/application/ad_metrics.dart` | માપણી (D-069) |
| `lib/engines/ad_cap/ads_config.dart`, `lib/app/ads_environment.dart` | છ ID, rating, `--dart-define` |
| `lib/core/platform/admob/` | gateway (RI, App Open, events), `admob_full_screen`, UMP |
| `lib/ui/components/` | `ad_banner_slot` (સુધાર્યું), `ad_native_slot`, `rewarded_prompt`, `app_ads_lifecycle` |
| `lib/ui/strings.dart`, `lib/l10n/*.arb` | ad strings en/gu/hi |
| tests | +33 નવા (formats 22, metrics 5, strings 3, config +2…) |

## Batch 7d (થીમ-ઇનામ + banner/native/interstitial જોડાણ) — નવું (2026-10-25)
| ફાઇલ | કામ |
|---|---|
| `lib/domain/themes/theme_catalog.dart` | 6 થીમ + `ThemeStore` contract |
| `lib/application/theme_unlock_service.dart` | Rewarded થી unlock, expiry, ads-off=ખુલ્લી, બાળક=ad નહીં (D-071) |
| `lib/application/ad_moments.dart`, `ad_retry.dart` | interstitial પળ, banner retry |
| `lib/ui/components/` | `ads_scope`, `native_ad_feed`, `theme_picker_card`, banner સુધારો |
| `lib/ui/screens/` + `tokens` | shell (`adBannerBuilder`), settings (`themeSection`), suvichar (native), shopping (interstitial), `TuviTheme(seedArgb)` — બધા optional |
| strings | થીમ strings en/gu/hi |
| tests | +30 (catalog 5, unlock 15, moments 5, retry 3, strings 2) |

## Update 016 (2026-10-27) — થીમ unlock 7 દિવસ → 1 મહિનો (D-074)
| ફાઇલ | કામ |
|---|---|
| `lib/application/theme_unlock_service.dart` | `unlockDays = 30`, ફરી જુએ તો renew (જમા નહીં) |
| `test/application/theme_unlock_test.dart` | 7→30; no-stacking test + default-duration test (+1 test, કુલ 402) |

## Update 017 (2026-10-30) — Batch 7e-1: KeyStore adapter (D-075)
| ફાઇલ | કામ |
|---|---|
| `lib/core/platform/keystore/secure_key_store.dart` | `SecureKeyStore` (pure Dart): fail-closed, read-back, alias નિયમ, base64, error text માં key નહીં |
| `lib/core/platform/keystore/flutter_secure_storage_backend.dart` | **એકમાત્ર** file જે plugin ને અડે; Android `resetOnError: false` |
| `lib/core/crypto/crypto_errors.dart` | `KeyStoreException` + `KeyStoreFailure {locked, failed}` |
| `scripts/patch_android_security.py` (+ `test_patch_android_security.py`) | `android:allowBackup="false"`, `--check`, workflow માં step |
| `scripts/sandbox_verify/stubs/flutter_secure_storage/` | type stub, signatures સત્તાવાર v11.2.0 source થી |
| `test/core/platform/secure_key_store_test.dart` | 17 tests: સહિત "બગડેલું store ક્યારેય બીજી ઓળખ નથી બનાવતું" |
| `pubspec.yaml` | `flutter_secure_storage: 11.2.0` (exact) |

## Update 027 (2026-11-17) — UI compile-ચકાસણી (D-084)
| ફાઇલ | કામ |
|---|---|
| `scripts/sandbox_verify/ui_check.sh` | Flutter SDK વગર `lib` ને સાચા Flutter 3.47.9 સોર્સ સામે analyze (`bash scripts/sandbox_verify/ui_check.sh [lib/ui]`) |
| `scripts/sandbox_verify/stubs/google_mobile_ads_ui_additions.dart.txt` | ad widget ની stub (સત્તાવાર v9.1.0 signatures) |
| `setup_once/scaffold-platforms.yml` | Flutter tag 3.47.1 → 3.47.9 (ચકાસેલું) |
| સફાઈ | `election_rules`, `family_structure_rules` ના unused import; 5 test files ના unused import/variable |

## Update 026 (2026-11-15) — Projectors, ભાગ 8 (છેલ્લો): Family Bridge (D-083) + પૂર્ણતા-guard
| ફાઇલ | કામ |
|---|---|
| `lib/application/bridge_projector.dart` | `reduceBridge` (HLC; છોડવું અંતિમ; remoteApproved ક્યારેય નહીં) + projector |
| `lib/application/bridge_rules.dart` | manager / parent / પોતે નિયમો |
| `lib/application/bridge_service.dart` | છોડેલા bridge માં ઉમેરવું → `closed` |
| `test/security/emitted_entities_have_rules_test.dart` | નવું guard: લખાતા entity ⊆ નિયમ ⊆ projector |
| tests | `bridge_replication_test` (6) · `bridge_e2e_test` (2) · guard (2) |
**✅ બધા projectors પૂરા:** કોઈ service નો op એવો નથી જે બીજા ફોન પર લાગુ ન થાય કે નિયમ વગરનો હોય.
**બાકી (projector નહીં, બીજા પ્રકારનું):** સ્થાનના બિંદુઓ ની ચેનલ, call/notification ops, cross-family bridge messages, FileTransferEngine ↔ mesh.

## Update 025 (2026-11-13) — Projectors, ભાગ 7: ફાઇલ (D-082)
| ફાઇલ | કામ |
|---|---|
| `lib/application/file_projector.dart` | `reduceFile` (સૌથી વહેલો HLC જીતે) + projector |
| `lib/application/file_rules.dart` | `FileAnnouncementRules` — સંદેશ-જોડાણ, Little One, નામ, કદ |
| `test/support/two_phones.dart` | હવે અસલી chat/suvichar projector સાથે (અગાઉ Noop — chat e2e શક્ય નહોતું) |
| `test/support/family_replication.dart` | Receiver માં chat/poll projector + entities |
| tests | `file_replication_test` (6) · `file_e2e_test` (3, બે ફોન) |
**બાકી projector:** bridge (ફક્ત). **ઉપરાંત:** સ્થાનના બિંદુઓ ની ચેનલ, call/notification ops, FileTransferEngine ને અસલી mesh સાથે જોડવું.

## Update 024 (2026-11-11) — Projectors, ભાગ 6: સ્થાન-સંમતિ (D-081) + `TwoPhones` test સાધન
| ફાઇલ | કામ |
|---|---|
| `lib/application/location_projector.dart` | `reduceLocationConsent` (HLC, છેલ્લું જીતે) + projector |
| `lib/application/location_rules.dart` | માલિક/parent નિયમ, આકાર |
| `test/support/two_phones.dart` | બે અસલી સહી-વાળા ફોન (Mom/Dad) — બધા આગલા e2e tests માટે |
| tests | `location_replication_test` (5) · `location_e2e_test` (3) |
**બાકી projectors:** file, bridge. **ઉપરાંત:** સ્થાનના બિંદુઓ (fix) ની ટૂંકા-આયુષ્ય ચેનલ, call/notification ops.

## Update 023 (2026-11-09) — Projectors, ભાગ 5: બાળકની પ્રોફાઇલ + બાળ-સુરક્ષા (D-080)
| ફાઇલ | કામ |
|---|---|
| `lib/application/child_profile_projector.dart` | `reduceChildProfile` (HLC ફોલ્ડ, ફક્ત parent બદલે) + projector |
| `lib/application/child_rules.dart` | `child` ops ના આકાર/ભૂમિકા નિયમો |
| `lib/application/op_authorizer.dart` | chat બનાવવામાં Little One allow-list; અજાણ્યો સભ્ય = રાહ |
| `lib/application/household_rules.dart` | Little One status audience |
| `lib/application/calendar_rules.dart` | parent બાળકનો birthday |
| `lib/application/child_profile_service.dart` | re-setup ફક્ત parent |
| tests | `child_profile_replication_test` (7) + e2e બે ફોન (parent allow-list બદલે) |
**બાકી projectors:** location, file, bridge.

## Update 022 (2026-11-07) — Projectors, ભાગ 4: રોજિંદું (task/shopping/status/event/birthday) (D-079)
| ફાઇલ | કામ |
|---|---|
| `lib/application/household_reducers.dart` | શુદ્ધ functions: ops (HLC ક્રમ) → વસ્તુ; remove અંતિમ |
| `lib/application/household_projector.dart` | ops સાચવી ફરી બનાવે; `restore` |
| `lib/application/household_rules.dart` | task/shopping/status ના નિયમો |
| `lib/application/calendar_rules.dart` | event/birthday ના નિયમો |
| `lib/app/secure_sync_stack.dart` | HouseholdProjector + local feed (Composite) |
| tests | `household_replication_test` (7) + e2e બે ફોન (ખરીદી ટિક) |
**બાકી projectors:** location, file, bridge, child-profile (+ તેનાથી birthday/status ના parent નિયમો).

## Update 021 (2026-11-05) — Projectors, ભાગ 3: no-confidence + "સાદી બહુમતી નહીં" (D-078)
| ફાઇલ | કામ |
|---|---|
| `lib/application/no_confidence_projector.dart` | proposal + approvals (set, idempotent) |
| `lib/application/no_confidence_rules.dart` | propose/approve/decide નિયમો + `noConfidenceStatusAt` (બીજા નિયમો પણ વાપરે) |
| `lib/application/election_rules.dart` | majority ચૂંટણી = પસાર દરખાસ્ત + જૂનો head candidate નહીં |
| `lib/application/no_confidence_service.dart` | passed/expired op, `finalize(actorId:)`, election ને `proposalId` |
| `lib/application/election_service.dart` | majority ને `proposalId` જોઈએ (નહીંતર `notAllowed`) |
| tests | `no_confidence_replication_test` (10); `election_replication_test` હવે અસલી no-confidence થી; જૂના 5 service tests માં `proposalId` |
**બાકી projectors:** location, status, task, shopping, event, birthday, file, bridge, child-profile.

## Update 020 (2026-11-03) — Projectors, ભાગ 2: election + headship (D-077)
| ફાઇલ | કામ |
|---|---|
| `lib/application/election_projector.dart` | `election`/`electionBallot` લાગુ (ballot idempotent) |
| `lib/application/election_rules.dart` | શરૂઆત, મત, finish, 2જો round ના નિયમો |
| `lib/application/family_structure_rules.dart` | head બદલવું = દરેક ફોન મત ફરી ગણે; "settled" શરત |
| `lib/application/family_projector.dart` | `fromHead` — જૂનો head-change બધે સરખી રીતે છૂટે |
| `lib/application/election_service.dart` | op માં voters/head/round; finish + revote ops; `finalize(actorId:)` |
| `lib/application/family_service.dart` | `transferHeadship(actorId, electionId)` + `fromHead` |
| `lib/domain/family/election.dart` | `fromOp` / `toOpPayload` |
| tests | `election_replication_test` (16) + e2e બે ફોન (ચૂંટણી પછી head બંને પર બદલાય) |
**બાકી projectors:** no-confidence (+vote), location, status, task, shopping, event, birthday, file, bridge, child-profile.

## Update 019 (2026-11-02) — Projectors, ભાગ 1: family/member/join (D-076)
| ફાઇલ | કામ |
|---|---|
| `lib/application/family_projector.dart` | ops સાચવી HLC ક્રમમાં family ફરી બનાવે; tombstone; invalid (head વગર) સાચવે નહીં |
| `lib/application/family_structure_rules.dart` | receive-side નિયમો (bootstrap, role, remove, join) — `op_authorizer.dart` 400 લીટી હેઠળ રાખવા અલગ |
| `lib/application/op_emitter.dart` | `localProjector`: પોતાના ops પણ projector ને |
| `lib/application/family_service.dart` | op માં createdAt · approve પર `join` approved · `oldHeadBecomes` |
| `lib/domain/family/join_request.dart` | `fromJson` |
| `lib/app/secure_sync_stack.dart` | FamilyProjector જોડ્યું (`joinRequests` જરૂરી પરિમાણ) |
| tests | `family_projector_test` (15) · `family_projector_security_test` (8) · `app/family_replication_test` (4, બે asli signing stack) + support |
| જૂના tests સુધાર્યા | 4 (structure ops હવે rules ધરાવે; "નિયમ વગરના entity deny" test અસલી બાકી entities પર) |
**બાકી projectors:** election (+ headship), no-confidence, location, status, task, shopping, event, birthday, file, bridge, child-profile.

## ⚠️ સુધારો (2026-10-31): projectors ની ઊણપ
`OpProjector` ફક્ત `ChatPollProjector` અને `SuvichaarProjector`. બાકીના services (family, election, no-confidence, location, status, task, shopping, event, birthday, file, bridge, child-profile) ના ops બીજા ફોન પર લાગુ થતા નથી. **આગલો batch: આ projectors** (દરેક માટે authorizer નિયમ + 2-device test), પછી `main.dart`/persistence. વિગત: `STATUS.md` → "અસલી release હિસાબ".

## હજી બાકી (મોટો ભાગ)
storage (SQLCipher), crypto adapter, mesh (iroh) adapter, firebase gateways (FlutterFire+REST), સમગ્ર UI/screens, auth, family, chat, polls UI, map, calls, files, widgets, notifications, kids, lost-device, household modules, extras, games, l10n, Android Kotlin, build workflow.
**અંદાજ:** Batch 1–6 ≈ 33–36% કુલ કામ (persistence, crypto, mesh adapter, calls, files, Android native, બાકી screens/modules હજી બાકી).

## આગલો batch (Batch 7c, દરખાસ્ત) — **KeyStore + app shell + persistence + mesh**
1. **Packages docs થી ચકાસવા** (web search): drift+SQLCipher, flutter_riverpod, go_router, flutter_local_notifications, geolocator, permission_handler, firebase_core/auth/firestore/remote_config, cryptography/sodium, crypto (SHA-256), iroh_flutter, flutter_webrtc. Version pin → pubspec.
2. ✅ **Crypto adapter + OpVerifier** (Batch 7a). બાકી: KeyStore adapter, bootstrap માં જોડવું, persistent DeviceKeyDirectory, **T-30 role-authorization**
3. Persistence: drift repositories + encrypted DB
4. iroh `MeshTransport` adapter + Pairing
5. FirebaseGateway (Android FlutterFire + Desktop REST)
