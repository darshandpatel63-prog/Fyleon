# THREAT MODEL (v0.1) — T-nn
> **C-nn ≙ T-nn નું control** (દા.ત. C-07 = T-07 નું રક્ષણ).

| ID | Threat | Control (પ્રારંભિક) |
|---|---|---|
| T-01 | નકલી peer/device જોડાય | device keys, pairing approval |
| T-02 | Rollback/replay ડેટા | signed op-log, HLC, term numbers |
| T-03 | ચોરાયેલ device | remote revoke, local encryption |
| T-04 | Hub ખરાબ/ચોરી | Hub પાસે push keys નહીં, data encrypted |
| T-05 | Split-brain | CRDT merge, lease |
| T-06 | Chat key leak, multi-device | established protocol, key rotation |
| T-07 | Location secretly track | consent, indicator, revoke, audit |
| T-08 | Stale location live તરીકે | timestamp + "જૂનું" લેબલ |
| T-09 | Invite abuse | expiry, approval, rate limit |
| T-10 | Double vote | member key, freeze voter list |
| T-11 | Head takeover | 2/3, cooling, notify |
| T-12 | Family Bridge માંથી અંદરનો ડેટા વાંચવો | અલગ keys, tests |
| T-13 | Authorized Access નો દુરુપયોગ | owner approval, expiry, audit, password સંગ્રહ નહીં |
| T-14 | બાળકોનો ડેટા leak | minimal, encrypt |
| T-15 | Parent account hijack | 2-step, re-auth |
| T-16 | બાળક controls બંધ કરે | tamper detect + alert |
| T-17 | Malicious file/path traversal | sandbox, hash, fuzz |
| T-18 | Ring/lock નો stalker દુરુપયોગ | માલિકની પૂર્વ-મંજૂરી, log, notification |
| T-19 | Referral/points fraud | server verify, caps |
| T-20 | Entitlement નકલી (modded app) | server verify |
| T-21 | Fake ad/notification | નીતિ + review |
| T-22 | Zip workflow દુરુપયોગ | path checks, `.github/` block, size cap |
| T-23 | Supply chain (packages) | pin, SBOM, audit |
| T-24 | Coordinator downtime | local-first, graceful |
| T-25 | Screenshot/status leak | પ્રામાણિક ચેતવણી |
| T-26 | Sync માં સહી ચકાસણી વગર ops | `SignatureOpVerifier` (Ed25519) + `verifier` ફરજિયાત (D-057). **કોડ+test ✅ (shim); bootstrap માં જોડવું + pairing બાકી → ત્યાં સુધી mesh બંધ** |
| T-27 | અયોગ્ય સુવિચાર બાળકને દેખાય | બાળકોની ચેનલ ફક્ત મોટા; Little One ને ફક્ત મોટાઓનો પરિવાર-સુવિચાર |
| T-28 | ફાઇલ chat ની બહારના device ને અપાય | peer↔member ચકાસણી (crypto સાથે); હમણાં TODO |
| T-29 | નકલી call invite | OpVerifier/સહી + PeerDirectory ચકાસણી; નાના બાળક નિયમ તરત |
| T-30 | સહી સાચી પણ અધિકાર નથી (બીજાના નામે મત, બીજાના નામે સંદેશ, અયોગ્ય poll) | `FamilyOpAuthorizer`+`AuthorizingProjector` (D-065): **chat/message/poll/ballot/suvichar + family/member/join (D-076) + election/ballot/headship (D-077) + no-confidence (D-078) + task/shopping/status/event/birthday (D-079) + child profile અને બાળકોના નિયમો (D-080) + location સંમતિ (D-081) + ફાઇલ announcement (D-082) + Family Bridge (D-083) માટે ✅ tested. **હવે કોઈ service ના ops એવા નથી જેના receive-નિયમ ન હોય** (guard test). ⏳ ખુલ્લું: status, task, shopping, event, birthday, file, bridge, child ops (projector જ નથી → default deny, test સાથે). **Headship નું બદલાવું દરેક ફોન પોતે recount કરીને જ માને** (D-077); ગણતરી ત્યારે જ માન્ય જ્યારે ખૂટતા કોઈ પણ મત પરિણામ ન પલટાવી શકે. ⚠️ **નબળાઈ:** મતદાર યાદી ચોક્કસ "બધા adults" હોવી જોઈએ; election શરૂ થતાં જ કોઈ નવો adult જોડાય તો એ election બીજા ફોન પર નકારાય (સલામત, પણ અસુવિધા). ⚠️ **Bootstrap trust anchor:** જે device પર હજી family નથી, ત્યાં paired (સહી ચકાસેલા) device ની પહેલી family/founder ops સ્વીકારાય — pairing માં key નોંધણી ખોટી હોય તો અહીં ખુલે; join request ની સંખ્યા પર મર્યાદા (spam) હજી નથી. મતદાન બંધ થયાની તારીખ stamp પર આધારિત (back-date જોખમ) |
| T-31 | Revoked device જૂની તારીખના ops બનાવે | D-058: revoke પછીના reject; back-dating **અવશેષ જોખમ** |
| T-32 | Ed25519 small-order key / malleable સહી | `ed25519_checks.dart` (D-055) + tests; mutation ચકાસ્યું |
| T-33 | Pure-Dart crypto અનઓડિટેડ / side-channel | અવશેષ જોખમ; Gate D પહેલા libsodium સાથે સરખામણી/review |
| T-34 | જાહેરાત બાળકને / Families નીતિ / DPDP | બાળક માટે SDK/consent/request શૂન્ય (D-063, tested). ⏳ Play Families + DPDP + UMP **સમીક્ષા બાકી**; prod default = off |
| T-35 | પોતાની live ad પર tap (invalid traffic → account ban) | debug માં live ક્યારેય નહીં (D-062, tested); release gate `--require-live` |
| T-36 | Ad SDK થી ગોપનીયતા (Advertising ID, IP) | ફક્ત consent આપનાર પુખ્ત; DATA_MAP; ads default off |
| T-37 | Manifest માં AdMob App ID ગુમ → app launch પર crash | `patch_android_admob.py` + `--check` (scaffold workflow માં) |
| T-38 | જાહેરાતો UX બગાડે (વચ્ચે અટકાવે, નવા વપરાશકર્તાને હેરાન, વારંવાર) → લોકો app છોડે | `AdUxRules`/`AdUxGuard` (D-067): natural pause, 24 કલાક grace, gap, દૈનિક મર્યાદા, app open ફક્ત પાછા ફરતા; metrics થી દેખરેખ. ⏳ **આંખે UX ચકાસ્યો નથી** (Flutter UI ચલાવ્યું નથી) |
| T-39 | Device key store: ખરાબ/લૉક થયેલું OS secret store "key નથી" જેવું દેખાય → નવી device ઓળખ બને | `SecureKeyStore` fail-closed + read-back, Android `resetOnError:false` (D-075) ✅ tested (sandbox); ⏳ device પર untested |
| T-40 | Android auto-backup ચાલુ → key સામગ્રી cloud backup માં | `scripts/patch_android_security.py --check` (CI) (D-075) ✅ script tested; ⏳ manifest હજી generate થયું નથી |
| T-41 | નકલી family/member/join ops: બીજો founder, પોતાને manager બનાવવું, ખોટા નામે join, કાઢેલો પાછો | `FamilyProjector` (log→fold) + `FamilyStructureRules` (D-076) ✅ tested; ⚠️ bootstrap trust anchor = pairing; join spam મર્યાદા નથી |
| T-42 | ચૂંટણીમાં ગોલમાલ: મતદાર બાકાત, બીજાના નામે મત, પોતાને head જાહેર કરવો, બે ચૂંટણીનો ઝઘડો | `ElectionRules` + દરેક ફોન recount, "settled" શરત, `fromHead` fold (D-077) ✅ tested |
| T-43 | સાદી બહુમતીથી head બદલવો (2/3 + 7 દિવસ બાયપાસ) | majority ચૂંટણી = પસાર થયેલી દરખાસ્ત; `NoConfidenceRules` (D-078) ✅ tested; ⚠️ નીતિ તમારા નિર્ણય પર |
| T-44 | રોજિંદા data ની નકલી ફેરફારી: બીજાનું કામ પૂરું, બીજાનું status/event/birthday કાઢવું, ખોટી તારીખ | `household_rules`, `calendar_rules` + fold (D-079) ✅ tested |
| T-45 | Status નો "audience" ફક્ત દેખાડવામાં લાગુ: op બધા family ફોન પર પહોંચે છે, એટલે બદલાયેલી app બીજાનું "ફક્ત પપ્પાને" status વાંચી શકે | **હમણાં નિવારણ નથી (ખુલ્લું જોખમ).** સાચો ઉકેલ: payload audience-વાર encrypt કરવું; બાળક (Little One) માટે ખાસ મહત્વનું |
| T-46 | બાળક (Little One) ની સુરક્ષા તોડવી: બદલાયેલી app અજાણ્યા મોટા સાથે બાળકનો chat બનાવે, બાળકનું status અનિચ્છિત લોકોને બતાવે, કોઈ પણ adult બાળકનું profile પોતાના હાથમાં લે | `ChildProfileProjector` (parent જ બદલે, દરેક ફોન સરખું), chat બનાવવામાં allow-list ચકાસણી (બીજા ફોન પર પણ), Little One status audience ચકાસણી, `ChildProfileService.setup` ફરી ફક્ત parent (D-080) ✅ tested; ⚠️ જે adult પહેલા setup કરે તે parent બને; head/manager override નથી |
| T-47 | સ્થાનની સંમતિમાં ગોલમાલ: બીજાનું સ્થાન પોતાને ખોલવું, જૂનો "ચાલુ" op મોડો આવીને revoke પાછો ખોલી દે, અંત વગરનું "temporary" share | `LocationRules` (ફક્ત માલિક અથવા Little One ના parent) + `reduceLocationConsent` (HLC, છેલ્લું જીતે) (D-081) ✅ tested; ⏳ સ્થાનના **બિંદુઓ** (fixes) નું ટ્રાન્સપોર્ટ હજી નથી (op-log માં જતા નથી), અને teen ના parent ની સંમતિ-પદ્ધતિ ઘડાઈ નથી |
| T-48 | ફાઇલ announcement માં ગોલમાલ: બીજાના નામે ફાઇલ, બીજાના સંદેશ પર પોતાની ફાઇલ ચોંટાડવી, બાળકને program (.apk/.exe) કે અજાણ્યો પ્રકાર, ખતરનાક નામ (`../`), અશક્ય કદ | `FileAnnouncementRules` (મોકલનાર=લેખક, chat સભ્ય, સંદેશ સાથે જોડાણ, Little One પ્રકાર-નિયમ, નામ sanitize, કદ/hash/chunk) + `reduceFile` (એક id → સૌથી વહેલો HLC જીતે) (D-082) ✅ tested; ⚠️ **ઘડિયાળ પાછળ કરીને** (back-date) વહેલો stamp બનાવવાનું જોખમ બાકી (T-30); ફાઇલના **bytes** ની hash-ચકાસણી `FileTransferEngine` માં (અલગ ટેસ્ટ), અસલી નેટવર્ક પર untested |
| T-49 | Family Bridge માં ગોલમાલ: manager વગરનું કોઈ "આપણે બહાર નીકળીએ"/"મંજૂર" લખે, Little One ને parent વગર bridge માં ઉમેરવો, છોડેલા bridge માં ફરી સભ્ય ઉમેરવો, બીજા કુટુંબની સંમતિ **જાતે જાહેર** કરવી | `BridgeRules` (manager / parent / પોતે) + `reduceBridge` (છોડવું અંતિમ) (D-083) ✅ tested. **`remoteApproved` જાણીજોઈને replicate થતું નથી** — બીજા કુટુંબની સહી-કરેલી સંમતિ વિના કોઈ ફોન "બીજા કુટુંબે હા પાડી" જાહેર ન કરી શકે; cross-family trust mesh સાથે ⏳ |
