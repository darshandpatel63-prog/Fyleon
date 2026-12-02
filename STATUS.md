# STATUS — Tuviboo
## 🆕 Update 027 (2026-11-17) — UI compile થાય છે ✅ (D-084) — APK ની દિશામાં મોટું પગલું
- 🎨 **30 UI files + આખી `lib` સાચા Flutter 3.47.9 સામે compile-ચકાસી: 0 error, 0 warning.** મારા sandbox માં Flutter SDK ઉતરતું નથી, એટલે Dart analyzer ને Flutter નો સત્તાવાર સોર્સ (અને engine નો `dart:ui` સોર્સ) GitHub થી આપીને ચલાવ્યું: `bash scripts/sandbox_verify/ui_check.sh`. આથી APK ના અવરોધ **③ "UI ક્યારેય compile થઈ નથી"** — **દૂર થયો**.
- ✅ **ચકાસેલા તથ્યો:** Flutter tag 3.47.9 છે; તેનું Dart = 3.13.7 (મારા sandbox જેવું જ); `pubspec ^3.13.0` બંધબેસે. Build workflow માં `3.47.1` → `3.47.9`.
- ⚠️ **શું સાબિત નથી:** દેખાવ/વર્તન (device પર), અને widget tests (`test/ui/*`) ચાલતા નથી (flutter_test જરૂરી). "compile થાય" ≠ "સુંદર/ચાલે".
- 🔧 **છુપી ભૂલ:** મારા પહેલાંના analyzer filter માં *indent વગરના* `warning` છટકી જતા હતા. સુધારીને ફરી તપાસ્યું: 2 unused import (lib) અને 5 (tests) મળ્યા — કાઢ્યા. (Errors પહેલાં પણ પકડાતા હતા.)
- 🧪 sandbox: **516 tests પાસ, 0 નિષ્ફળ**; સુધારેલા filter થી pure-Dart ભાગ 0 error/0 warning.
- 📱 **APK માટે હવે બાકી (તમારા પૂછ્યા મુજબ):** ① `lib/main.dart` + navigation + બધા services નું જોડાણ ② `android/` (CI `flutter create` + manifest patches — workflow તૈયાર, untested) ③ persistence (SQLCipher) ④ pairing + mesh (બે ફોન જોડવા) ⑤ Firebase sign-in. **ક્રમ: ① → ③ → ④.** ① માં જ "એક ફોન પર ખુલતું app (memory માં)" શક્ય બનશે — તે APK હું તમને workflow સાથે આપી શકું, પહેલાં ચેતવણી સાથે (data બંધ કરતાં ભૂંસાશે).
- ⏭️ **આગળ:** `main.dart` + app bootstrap (હવે compile-ચકાસી શકાય એવું).

## 🆕 Update 026 (2026-11-15) — બધા projectors પૂરા ✅ (D-083)
- 🎉 **"બીજા ફોન પર લાગુ થવું" હવે બધા ડેટા માટે થઈ ગયું:** family, ચૂંટણી, અવિશ્વાસ, રોજિંદું, બાળ-પ્રોફાઇલ, સ્થાન-સંમતિ, ફાઇલ અને હવે **Family Bridge** (એક કુટુંબના ફોન વચ્ચે). બધા માટે: કોઈ પણ ક્રમે આવે તો સરખું પરિણામ, બદલાયેલી app ના ખોટા ops નકારાય, અને બે અસલી સહી-વાળા ફોન પર test.
- 🔒 **નવું સ્થાયી guard test:** (૧) કોઈ service નવો entity લખે અને તેના receive-નિયમ ન હોય → test નિષ્ફળ; (૨) નિયમ હોય પણ projector ન હોય → નિષ્ફળ. (બંને દિશામાં બગાડીને ચકાસ્યું.) એટલે ભવિષ્યમાં "નિયમ ભૂલી જવું" શક્ય નથી.
- 🌉 **Bridge નો નિર્ણય:** "બીજા કુટુંબે મંજૂર કર્યું" (`remoteApproved`) જાણીજોઈને replicate નથી — એનો પુરાવો બીજા કુટુંબની સહી-કરેલી સંમતિ જોઈએ (cross-family trust, mesh સાથે). નહીંતર કોઈ પણ ફોન જૂઠું જાહેર કરી શકે. છોડવું અંતિમ છે.
- 🧪 sandbox: **516 tests પાસ, 0 નિષ્ફળ** (+10); 7 mutation check ✅. `dart analyze` 0 error/warning. Flutter માં હજી કંઈ ચાલ્યું નથી.
- 🛠️ નોંધ: આ સત્રમાં sandbox reset થયું (કામ-નકલ ગઈ); મૂળ zip + 025 zip માંથી પાછું ગોઠવીને bridge નું કામ ફરી કર્યું અને બધું ફરી ચકાસ્યું (baseline 506 ✅ → 516 ✅).
- ⏭️ **આગળ (હવે "નેટવર્ક/પ્લેટફૉર્મ" નો ભાગ):** ① સ્થાનના બિંદુઓ ની ટૂંકા-આયુષ્ય ચેનલ ② call/notification ops ③ `main.dart` + navigation (UI compile ચકાસણી સાથે) ④ persistence (SQLCipher; restart પર ops ફરી ચલાવવા) ⑤ pairing + mesh ⑥ cross-family bridge. **APK માટેનો ક્રમ: ③ → ④ → ⑤.**

## 🆕 Update 025 (2026-11-13) — ફાઇલ announcement ✅ (D-082)
- 📎 **ફાઇલ મોકલવાની જાહેરાત (નામ, કદ, hash) બીજા ફોન પર ચાલે છે** — chat અને સંદેશ સાથે. બે ફોન test: Mom એ chat બનાવી ફાઇલ મોકલી → Dad ના ફોન પર દેખાઈ.
- 🛡️ **દરેક ફોન ફરી ચકાસે:** ખોટા નામે ફાઇલ નહીં · બીજાના સંદેશ પર પોતાની ફાઇલ ચોંટાડી ન શકાય · ખતરનાક નામ (`../`) નહીં · અશક્ય કદ નહીં · **Little One ના chat માં program (.apk/.exe) કે અજાણ્યો પ્રકાર નહીં** (પહેલાં ફક્ત મોકલનારની app ચકાસતી). એક file-id માટે બે વર્ણન આવે (કોઈ બીજા સભ્યે નકલી) તો **સૌથી વહેલું જીતે, બધા ફોન પર સરખું** — e2e test એ સાબિત કર્યું.
- 🔧 test સાધન સુધાર્યું: `TwoPhones` માં અગાઉ chat projector જ નહોતું (Noop) — હવે અસલી app જેવું, એટલે chat-આધારિત બે-ફોન tests શક્ય.
- 🧪 sandbox: **506 tests પાસ, 0 નિષ્ફળ** (+9); 7 mutation check ✅ (બધા પકડાયા). `dart analyze` 0 error/warning. Flutter માં હજી કંઈ ચાલ્યું નથી.
- ⚠️ **ખુલ્લું:** ઘડિયાળ પાછળ કરીને "સૌથી વહેલો" stamp બનાવવાનું જોખમ (T-30, જૂનું). ફાઇલના **bytes** નું અસલી mesh પર ટ્રાન્સફર હજી જોડાયું નથી (engine અલગ tested).
- ⏭️ **આગળ:** છેલ્લો projector: bridge. પછી સ્થાનના બિંદુઓ ની ચેનલ, call/notification ops → પછી `main.dart`, persistence, mesh+pairing.

## 🆕 Update 024 (2026-11-11) — સ્થાન-સંમતિ ✅ (D-081) + APK નો જવાબ
- 📍 **"કોણ કોનું સ્થાન જોઈ શકે" (consent) બીજા ફોન પર ચાલે છે:** ફક્ત માલિક (અથવા Little One ના parent) આપે/પાછું લે; **છેલ્લો નિર્ણય જીતે**; **જૂનો "હા" મોડો આવીને પાછી ખેંચેલી સંમતિ ફરી ખોલી ન શકે**. બે ફોન test: Dad એ આપી → Mom ના ફોન પર; પાછી લીધી → બંધ; Mom ની બદલાયેલી app Dad નું સ્થાન પોતાને ખોલવા જાય → **નકારાયું**.
- ⏳ **સ્થાનના બિંદુઓ (fixes) હજી બીજા ફોન પર જતા નથી** (op-log માં જાણીજોઈને નહીં; ટૂંકા-આયુષ્ય ચેનલ mesh સાથે બનશે). સંમતિ તૈયાર છે, બિંદુઓ પછી.
- 🧪 sandbox: **497 tests પાસ, 0 નિષ્ફળ** (+8); 7 mutation check ✅. `dart analyze` 0 error/warning. નવું સાધન `test/support/two_phones.dart` (અસલી બે-ફોન tests હવે સહેલા).
- 📱 **APK વિશે (તમે પૂછ્યું):** **હમણાં બનાવી ન શકાય** — પ્રામાણિક કારણો: ① `lib/main.dart` નથી (app ખુલે જ નહીં) ② `android/` માં ફક્ત આઇકન છે, manifest/gradle નથી (CI `flutter create` થી બનાવશે) ③ **30 UI files ક્યારેય Flutter થી compile થઈ નથી** — મારા sandbox માં Flutter SDK ઉતરતું નથી (`storage.googleapis.com` બંધ), એટલે ભૂલો અગાઉથી પકડાય નહીં; તમે ફોન પર CI log થી સુધારવા બેસો તો ધીમું પડે ④ બન્યું પણ હોય તો app **એક ફોન, memory માં** — બંધ કરો એટલે data ગયો (persistence નથી), બીજા ફોન સાથે જોડાણ નથી (mesh/pairing નથી), sign-in નથી. એટલે તમારા કહ્યા મુજબ **અત્યારની લાઇનમાં જ કામ ચાલુ**. **APK workflow ક્યારે?** ન્યૂનતમ: `main.dart`+navigation, persistence (SQLCipher), pairing+mesh (અને UI compile ચકાસણી). તે પછી પહેલું બે-ફોન APK. હું એ ક્રમ જાતે યાદ અપાવીશ.

## 🆕 Update 023 (2026-11-09) — Projectors ભાગ 5: બાળકની પ્રોફાઇલ + બાળ-સુરક્ષા ✅ (D-080)
- 👶 **Little One ની પ્રોફાઇલ (parents, કોની સાથે વાત કરી શકે, રોજની મર્યાદા) બીજા ફોન પર ચાલે છે:** ફક્ત હાલના parent જ બદલી શકે, અને બધા ફોન પર એક જ પરિણામ. **બે ફોન test:** Mom એ બાળક setup કર્યું, Dad એ પોતાના ફોનથી allow-list બદલી → Mom ના ફોન પર દેખાઈ.
- 🛡️ **ત્રણ બાળ-સુરક્ષા ખાડા બંધ (હવે દરેક ફોન ફરી ચકાસે):** (૧) Little One સાથે અજાણ્યા adult નો chat બનાવી શકાતો — પહેલાં ફક્ત મોકલનારની app ચકાસતી, બદલાયેલી app બાયપાસ કરી શકતી. (૨) Little One નું status ફક્ત allow-list ને. (૩) parent બાળકનો જન્મદિવસ સેટ કરી શકે.
- 🔧 **બે સુધારા:** `setup` ફરી ચલાવવું હવે ફક્ત હાલના parent (પહેલાં કોઈ પણ adult બાળક "હાથમાં લઈ" શકતો). Chat માં હજી ન આવેલો સભ્ય હવે *રાહ જુએ* (પહેલાં કાયમી નકાર — family ના ops મોડા આવે તો chat ખોવાઈ જતો: ક્રમની છુપી ભૂલ).
- ⚠️ **ખુલ્લું:** જે adult પહેલા setup કરે તે parent બને; head/manager override નથી. **જરૂર હોય તો કહો** — ઉમેરી શકાય.
- 🧪 sandbox: **489 tests પાસ, 0 નિષ્ફળ** (+8); 8 mutation check ✅ (parent-only, re-setup, HLC ક્રમ, chat allow-list, status audience, birthday, service, local feed; 2 શરૂઆતમાં છટકી ગયા → test મજબૂત કર્યો). `dart analyze` 0 error/warning. Flutter માં હજી કંઈ ચાલ્યું નથી.
- ⏭️ **આગળ:** બાકીના projectors: location, file, bridge (+ call/notification ops). પછી `main.dart`, persistence, mesh+pairing.

## 🆕 Update 022 (2026-11-07) — Projectors ભાગ 4: રોજિંદું જીવન ✅ (D-079)
- 🛒 **કામ (task), ખરીદી યાદી, status, કાર્યક્રમ (event), જન્મદિવસ** હવે બીજા ફોન પર ચાલે છે — કોઈ પણ ક્રમે આવે તો પણ બધા ફોન પર સરખું; કાઢી નાખેલું પાછું ન આવે; બે ફોન પર ટિક કરે તો પછીનું જીતે. **બે અસલી ફોન વચ્ચે test:** પપ્પાએ પોતાના ફોન પર દૂધ ટિક કર્યું → મમ્મીના ફોન પર દેખાયું.
- 🛡️ **નિયમો:** કામ પૂરું કરે ફક્ત જેને સોંપ્યું/બનાવનાર/manager; status ફક્ત લેખક કાઢે અને 24 કલાકથી વધુ નહીં; event ફક્ત બનાવનાર/manager; જન્મદિવસ પોતાનો અથવા manager. જે હજી ન આવેલી વસ્તુ પર આધારિત હોય તે રાહ જુએ, ચોક્કસ ખોટું હોય તે જ નકારાય — એટલે બધા ફોનના નિર્ણય સરખા.
- ⚠️ **ખુલ્લું જોખમ (નવું, T-45):** status નો "audience" ફક્ત દેખાડવામાં લાગુ છે; op બધા family ફોન પર પહોંચે છે, એટલે બદલાયેલી app બીજાનું "ફક્ત પપ્પાને" status વાંચી શકે. બાળકો માટે ખાસ મહત્વનું; સાચો ઉકેલ audience-વાર encryption.
- ⏳ માતા-પિતા બાળકનો જન્મદિવસ કે Little One નું status audience ત્યારે જ બીજા ફોન પર લાગુ થશે જ્યારે child-profile projector બને.
- 🧪 sandbox: **481 tests પાસ, 0 નિષ્ફળ** (+8); 7 mutation check ✅ (કાઢવું અંતિમ, HLC ક્રમ, status કાઢવું, task પૂરું, status આયુષ્ય, જન્મદિવસ, local feed). `dart analyze` નવી files 0 issue. Flutter માં હજી કંઈ ચાલ્યું નથી.
- ⏭️ **આગળ:** બાકીના projectors: child-profile (સૌથી મહત્વનું: બાળકોની સલામતી નિયમો), location, file, bridge. પછી `main.dart`, persistence, mesh+pairing.

## 🆕 Update 021 (2026-11-05) — Projectors ભાગ 3: અવિશ્વાસ દરખાસ્ત ✅ (D-078)
- 🗳️ **અવિશ્વાસ દરખાસ્ત બીજા ફોન પર ચાલે છે:** દરખાસ્ત, adults ની સંમતિ, "પસાર/સમયમર્યાદા પૂરી" ના પરિણામ. દરેક ફોન જાતે ચકાસે: **2/3 adults (head મત ન આપે) + 7 દિવસ**.
- ⚠️ **એક ખામી મળી અને સુધારી:** પહેલાં **કોઈ પણ adult ગમે ત્યારે** majority ચૂંટણી શરૂ કરી શકતો — એટલે સાદી બહુમતીથી head બદલાઈ જતો, સ્પેકના 2/3 + 7 દિવસ નિયમને બાયપાસ કરીને. હવે majority ચૂંટણી માટે **પસાર થયેલી દરખાસ્ત** જોઈએ (જૂનો head candidate નહીં); બધાની સંમતિવાળી (unanimous) ચૂંટણીને નહીં. **જો તમે સાદી બહુમતીથી પણ head બદલવો ઇચ્છતા હો તો કહો** — નિયમ ઢીલો કરી શકાય (D-078).
- 🧪 sandbox: **473 tests પાસ, 0 નિષ્ફળ** (+10); 7 mutation check ✅ (દરખાસ્ત વગર, cooling, ખોટા નામે મત, જૂનો head candidate, head દરખાસ્ત, "passed" ચકાસણી, approvals લાગુ). `dart analyze` lib+tests 0 error/warning. Flutter માં હજી કંઈ ચાલ્યું નથી.
- ⏭️ **આગળ:** બાકીના projectors: location, status, task/shopping/event/birthday, file, bridge, child-profile. પછી `main.dart`, persistence, mesh+pairing.

## 🆕 Update 020 (2026-11-03) — Projectors ભાગ 2: ચૂંટણી + headship ✅ (D-077)
- 🗳️ **ચૂંટણી બીજા ફોન પર ચાલે છે:** શરૂઆત, મતદાન, પરિણામ, ટાઈ પછી 2જો round, અને **મુખિયા (head) બદલવું** — બે અસલી સહી-વાળા ફોન વચ્ચે test થયું (Mom ના ફોને પરિણામ લખ્યું, Dad ના ફોન પર Dad head બન્યો).
- 🛡️ **ભરોસો નહીં, ગણતરી:** head બદલવાનો op ગમે તે adult લખી શકે, પણ **દરેક ફોન મત જાતે ફરી ગણે**; ખૂટતા કોઈ પણ મતથી પરિણામ પલટાઈ શકે તો રાહ જુએ. મતદાર યાદી બરાબર "બધા adults" જ; મત ફક્ત પોતાના નામે અને બંધ થયા પહેલાં.
- 🔁 બે election એક જ head સામે જીતે તો **પહેલો જીતે, બધા ફોન પર સરખું** (fromHead).
- 🧪 sandbox: **463 tests પાસ, 0 નિષ્ફળ** (+17); 6 mutation check ✅ (settled શરત, fromHead, વિજેતા, head-mismatch, voter-mismatch, મતદાર યાદી). `dart analyze` (pure Dart) 0 error/warning. Flutter માં હજી કંઈ ચાલ્યું નથી.
- ⚠️ **ખુલ્લું:** election શરૂ થતાં જ નવો adult જોડાય તો એ election બીજા ફોન પર નકારાય (સલામત, અસુવિધા). `finalize` માં app એ પોતાનો member id (`actorId`) આપવો પડશે.
- ⏭️ **આગળ:** બાકીના projectors: no-confidence (+મત), location, status, task/shopping/event/birthday, file, bridge, child-profile. પછી `main.dart`, persistence, mesh+pairing.

## 🆕 Update 019 (2026-11-02) — Projectors ભાગ 1: પરિવાર બીજા ફોન પર ✅ (D-076)
- 👨‍👩‍👧 **Family, સભ્યો અને join requests હવે બીજા ફોન પર ચાલે છે:** family વગરનો નવો device founder પાસેથી family શીખે, join માટે વિનંતી કરે, approval મળે, બીજો adult approve કરે તો founder ના ફોન પર પણ દેખાય — **બે અસલી સહી-વાળા stack વચ્ચે test થયું**.
- 🛡️ **નિયમો:** બીજો head/બીજી family deny · role બદલવું/કાઢવું ફક્ત manager · coHead ને ફક્ત head · ખોટા નામે join deny · કાઢેલો સભ્ય પાછો ન આવે · **headship નું બદલાવું હજી deny** (election replicate થાય પછી).
- 🔎 **e2e test એ બગ પકડ્યો:** founder નો પોતાનો device બીજાના op ને પોતાના જૂના ops સાથે ભેળવતો નહોતો → `OpEmitter.localProjector` ઉમેર્યું.
- 🧪 sandbox: **446 tests પાસ, 0 નિષ્ફળ** (+27); 4 mutation check ✅ (ક્રમ, tombstone, head-add, bootstrap) + local feed કાઢતાં 2 e2e tests પકડ્યા. `dart analyze` (pure Dart) 0 error/warning. Flutter માં હજી કંઈ ચાલ્યું નથી.
- ⏭️ **આગળ:** election projector (+ headship), પછી no-confidence · location · status · task/shopping/event/birthday · file · bridge · child-profile. પછી `main.dart`, persistence (restart પછી ops guarded projector માંથી ફરી ચલાવવા), mesh+pairing.
- ⚠️ ખુલ્લું જોખમ: bootstrap trust (pairing માં key ખોટી નોંધાય તો પહેલી family ખુલે) અને join-request spam મર્યાદા — `THREAT_MODEL.md` T-30.

## 🆕 Update 017 (2026-10-30) — Batch 7e-1: KeyStore adapter ✅ (D-075)
- 🔑 **Device key હવે OS ના secret store માં** (`flutter_secure_storage` **11.2.0**, exact pin). Live pub.dev પર ચકાસ્યું: 44 દિવસ જૂનું ✅, verified publisher, BSD-3, 5 platform. ⚠️ search cache માં "10.0.0 latest" દેખાયું પણ ખોટું હતું — live page પર 11.2.0.
- 🛡️ **Fail-closed:** store બગડે તો ભૂલ ફેંકાય, ક્યારેય "key નથી" નહીં (નહીંતર નવી ઓળખ બને). ભ્રષ્ટ value = ભૂલ; દરેક write પછી read-back; ભૂલ text માં key નહીં. Android `resetOnError: false` (plugin default ચૂપચાપ data ભૂંસે છે).
- 📵 **Android backup બંધ:** `scripts/patch_android_security.py` (`allowBackup="false"`) + scaffold workflow માં step.
- 🧪 sandbox: **419 tests પાસ, 0 નિષ્ફળ** (+17 નવા); mutation check ✅ (ભૂલ→null કરતાં 4 tests, read-back કાઢતાં 2 tests પકડ્યા); `dart analyze` 0 error/0 warning; python self-test 6 પાસ.
- ⚠️ **ચકાસ્યું નથી:** plugin wrapper ફક્ત type stub (સત્તાવાર source થી) સામે check થયો; **Android/Windows/Linux device પર built, untested**. Linux ને libsecret + keyring (gnome-keyring/KWallet), Windows build ને C++ ATL જોઈએ.
- 🔎 **નવી શોધ:** `android/` માં હાલ ફક્ત icons/res છે — `AndroidManifest.xml`/gradle નથી. તે `setup_once/scaffold-platforms.yml` (DRAFT, untested; Flutter tag 3.47.1 **unverified**) બનાવશે. AdMob App ID અને backup-off બંને patch ત્યાં જ લાગે છે.
- ⏭️ **આગળ (નવો ક્રમ):** ⓪ બધા entity ના projectors (ઉપર ઊણપ) · 7e માં હજી: ① `main.dart` + app bootstrap (`SecureSyncStack`, `AdsScope`, `ThemePickerCard` જોડવા) ② persistence (drift+SQLCipher, packages હજી verify નથી) ③ iroh mesh + pairing ④ Firebase gateways.
- 📦 આ zip માં 016 (થીમ 1 મહિનો) ની files પણ છે, એટલે 016 upload ન થયું હોય તો પણ સુરક્ષિત.

## 🆕 Update 016 (2026-10-27) — તમારા પ્રશ્નનો જવાબ લાગુ
- ❓ પ્રશ્ન `docs/specs/13_ADMOB.md` માં હતો ("7 દિવસ કે કાયમી?"). **તમારો જવાબ: 1 મહિનો** → **D-074**.
- થીમ rewarded ad થી **30 દિવસ** ખુલે (7 નહીં, કાયમી નહીં). ખુલ્લી હોય ત્યારે ફરી ad જુએ તો ફરી પૂરા 30 દિવસ — **જમા નહીં** (નહીંતર ઘણી ads થી લગભગ કાયમી થઈ જાય). જમા કરવું હોય તો કહો.
- 🧪 sandbox: **402 tests પાસ, 0 નિષ્ફળ** (+1 નવો); mutation check ✅ (જમા થવાનું પાછું લાવ્યા / 7 દિવસ કર્યા → tests પકડ્યા); `dart analyze` 0 error. UI/Flutter, Android/Windows/Linux હજી **built, untested**.
- ⏭️ **આગળ:** Batch 7e — KeyStore adapter + app bootstrap (`AdsScope`/`ThemePickerCard` જોડવા) + persistence (drift+SQLCipher) → mesh → Firebase gateways.

Update: 2026-11-17 | zip: tuviboo_update_027 (UI compile-ચકાસણી) — 016–026 સહિત | **7a ✅ Crypto · 7b ✅ T-30+Stack · 7c ✅ AdMob છ ads · 7d ✅ થીમ-ઇનામ + banner/native/interstitial જોડાણ**

## 🆕 Batch 7a + 7b (2026-10-22/23)
**7a:** Ed25519/XChaCha20/SHA-256 (`cryptography` 2.9.0), `SignatureOpVerifier`, verifier ફરજિયાત (D-054..D-058, `specs/12`). 🔎 package all-zero key ને valid માનતું હતું → રોક (D-055).
**7b (આ વખતે):**
- 📣 **AdMob — છએ ads** (`specs/13`): Native, Banner, Interstitial, Rewarded Interstitial, Rewarded, App Open. Test ads **debug માં આપોઆપ**, live **બંધ**, બાળકોને શૂન્ય. **UX રક્ષણ** (`AdUxRules`): નવા install ને 24 કલાક full-screen નહીં, 2 ads વચ્ચે ≥3 મિનિટ, દિવસમાં ≤4, interstitial ફક્ત શાંત ક્ષણે, RI પહેલા Google ની intro screen, App Open ફક્ત લાંબા સમય પછી પાછા ફરતા. **માપણી** (`AdMetrics`), rating **PG** (બદલી શકાય). Manifest App ID script (launch crash રોકવા).
- 🎨 **થીમ-ઇનામ (D-071, સમય D-074):** Rewarded ad = થીમ. 6 થીમ (2 મફત, 4 ad થી **1 મહિનો = 30 દિવસ**), પરિવાર-વ્યાપી, બાળકને ad બટન નહીં, ads બંધ હોય તો બધી ખુલ્લી. **Banner હંમેશા ચાલુ** (shell માં, retry સાથે), **Native** (Suvichar feed, દર 10), **Interstitial** (Shopping "Clear ticked" પછી). `AdsScope` ન હોય તો કોઈ ad નહીં. વિગત `specs/13`.
- 🛡️ **T-30** (`op_authorizer`): બીજાના નામે મત/સંદેશ, અયોગ્ય poll વગેરે receive પર નકારાય. 🔎 *પહેલા* `_ballot` કોઈ પણ સભ્યને બીજાના નામે મત આપવા દેતું હતું.
- 🔗 **`SecureSyncStack`**: સહી+verifier+authorizer+sync નું એક જ જોડાણ, 2-device end-to-end test.
- 🔔 notification: A+B બંને (D-060): low priority = silent deliver; quiet hours માં held.
- **🧪 ચકાસણી (sandbox, D-059):** `dart analyze` **0 error, 0 warning** (9 નાની lint info; પહેલા મેં 1 warning ગણ્યો ન હતો, સુધાર્યો); **401 tests પાસ, 0 નિષ્ફળ**; 1 file Flutter માંગે છે (`call_notify_misc_test`, તેનો બદલાયેલો engine નિયમ સીધી script થી ચકાસ્યો). Mutation checks ✅. **UI/Flutter, Android/Windows/Linux હજી "built, untested".** Ad adapters સત્તાવાર signatures ના stub સામે ✅; **સાત ad/થીમ widgets અને 5 બદલાયેલા screens (shell, settings, suvichar, shopping, tokens) ક્યારેય analyze/compile/ચલાવ્યા નથી**; UX આંખે જોયો નથી. `AdsScope`/`shellBannerBuilder`/`ThemePickerCard` app માં મૂકવાનું બાકી (app bootstrap નથી).
- **તમારે કરવાનું (ads live માટે):** AdMob માં Tuviboo નવી app નોંધવી (App ID + **6** ad unit ID). Founders Beta પછી. ⚠️ Play Families/DPDP/AdMob policy સમીક્ષા બાકી. વિગત `specs/13`.

## 📊 અસલી release હિસાબ (2026-10-31) — ગણતરી, અંદાજ નહીં
**"Original release" = Founders Beta** (બધું unlocked), Android + Windows + Linux, 197 features (8 billing/push ⏸ સહિત). iOS/macOS પછી, આમાં ગણ્યા નથી.
**રીત:** દરેક milestone (`docs/FEATURE_MAP.md`) ને 5 ભાગમાં માપ્યો, વજન: Logic 30 · UI 25 · Platform જોડાણ 25 · Storage 10 · Device test+store 10. Feature સંખ્યા મુજબ ભાર. **ભૂલ ±5 પોઇન્ટ.**

| ભાગ | હાલ | હકીકત |
|---|---|---|
| Logic (domain/services/engines) | ~62% | 516 tests પાસ (sandbox). **બધા** પ્રકારના data ✅ બીજા ફોન પર લાગુ (family, election, અવિશ્વાસ, રોજિંદું, બાળ-પ્રોફાઇલ, સ્થાન-સંમતિ, ફાઇલ, Bridge) |
| UI screens | ~28% | 13 screens લખ્યા (~3.7k લીટી), **Flutter માં ક્યારેય ચલાવ્યા નથી**; `main.dart`/navigation/sign-in screen નથી |
| Platform જોડાણ | ~9% | ફક્ત crypto ✅, KeyStore ✅, AdMob adapter ✅ (device પર untested). mesh, Firebase, location, calls, files, notifications, Kotlin = 0 |
| Storage (drift+SQLCipher) | 0% | હમણાં ફક્ત memory: app બંધ → data ગયો |
| Device test + store/કાયદો | 0% | કોઈ device પર ચાલ્યું નથી |
| **કુલ** | **~30%** | **બાકી ~70%** |

**Milestone મુજબ (અંદાજ):** M3 polls ~35% · M10 ads/થીમ ~40% · M1 skeleton ~28% · M2 ~22% · M7 ~16% · M4 ~15% · M8 ~15% · M9 ~11% · M5 calls ~9% · M6 hub ~7%.

**🔎 મોટી ઊણપ (ભાગ 1 ✅ family થયું):** `OpProjector` હવે chat/poll, suvichar અને **family/member/join** માટે છે. બાકી: location, status, task, shopping, event, birthday, file, bridge, child-profile ના ops એક ફોન પર બને છે પણ **બીજા ફોન પર લાગુ થતા નથી** (tests માં family હાથે copy કરેલી). એટલે "પરિવાર-વ્યાપી" ખરેખર ચાલતું નથી. આ આગલો batch છે (pure Dart, tests થઈ શકે).

**બાકીનું કામ (અંદાજ, વચન નહીં):** ~30–40 batch. સૌથી મોટા: ① projectors ② persistence ③ mesh+pairing+hub ④ Firebase sign-in ⑤ `main.dart`+navigation ⑥ calls/map/files ⑦ Android Kotlin (widgets, kids, lost-phone) ⑧ device test.
**તમારા (non-code) કામ:** AdMob account + 6 ad unit · Firebase project (Spark) · Google Play Console · Windows/Linux test device · કાયદાકીય સમીક્ષા (DPDP, Families policy).

## ✅ Repo ચકાસણી (2026-10-17)
user ની repo zip માં 009 ની **107/107 ફાઇલો હૂબહૂ સરખી**; કોઈ બાકી zip નથી; workflow ચાલે છે.

## Gates
- Gate A ✅ (2026-10-15)
- **Gate B ✅ મંજૂર (user "Start", D-039)** — `ARCHITECTURE_FREEZE.md` લૉક
- **Phase 7 (Build) શરૂ:** Batch 1 લખાયો → `CODE_PROGRESS.md`

## Gate B માં નવું (2026-10-16)
- **Desktop login = Firebase REST + browser OAuth** (verified: firebase_auth માં Linux નથી, google_sign_in માં desktop નથી)
- **flutter_webrtc** 5 platform ✅ (verified); **iroh_flutter** 5 platform ✅
- `docs/FEATURE_MAP.md`: 187 features → milestone → module → threat
- જાણીતી ઊણપ: E2EE માં forward-secrecy નથી (v1), TURN નથી, push નથી

## કેટલું પૂરું (પ્રામાણિક)
| ભાગ | % | નોંધ |
|---|---|---|
| Planning (catalog 191, Blueprint, specs 01–08) | ~65% | OD-10 અસર ઉમેરાઈ |
| Research | ~60% | 4 apps + ટેકનિકલ/કાયદા; regional/Windows બાકી |
| Security docs (v0.1) | ~60% | DATA_MAP, PERMISSIONS, KEY_REGISTER, RECOVERY, SUPPLY_CHAIN, ABUSE, THREAT, REGRESSION_MAP.json |
| Design DNA | ~25% | draft; **cute screens mock બાકી** |
| **App code** | **જુઓ નીચે "અસલી release હિસાબ"** | જૂનું ~49–51% ફક્ત logic-code માપતું હતું, આખા release માટે નહીં |
| Workflow apply-zip | 90% | local test પાસ; GitHub પર મૂકવું |

## હમણાં શું નક્કી થયું (2026-10-16)
- **OD-10 = 3:** billing અને બીજા ના ફોન પર push **પછી**. Firebase **Spark**: Auth, Firestore, Remote Config, App Check.
- **App ID** `com.tuviboo.app` (તમે "done" કહ્યું — પુષ્ટિ કરો)
- **Test devices:** 2 Android ✅ · Windows ? · Linux નથી (→ "built, untested")
- M0 = **ફક્ત Android**
- ⏸ અસર: SOS (બંધ app), remote ring/lock, plans/ads gating, referral discount — billing/push પછી. "Founders Beta": બધું unlocked.

## અભ્યાસ ના મુખ્ય શિક્ષણ (`docs/research/APP_STUDY.md`)
બેટરી, stale location, ખોખલું free tier, audio ads, teens નો વિશ્વાસ, parental bypass — બધું design નિયમ બન્યું. Briar એ સાબિત કર્યું કે P2P ને always-on Hub (mailbox) જોઈએ.

## સુધારવાનું / ખૂટે છે
1. **OD-12:** M0 ના APK કેવી રીતે બનાવવા (નીચે)
2. Cute screens mock (10 મુખ્ય) + Distinctness Test
3. Regional/Windows apps નો અભ્યાસ
4. App ID પુષ્ટિ; કિંમતો placeholder

## હવે શું બનાવવાનું (ક્રમ)
1. User: Gate B મંજૂર (5 પ્રશ્નો)
2. Cute screens mock (10 મુખ્ય)
3. **Code લખવાનું ચાલુ — Batch 7c:** KeyStore adapter (flutter_secure_storage, docs થી ચકાસીને) → app shell/`main.dart` માં `SecureSyncStack` + ads banner જોડવા → drift+SQLCipher → iroh mesh + pairing (key directory ભરવી) → member/join/election ops ના projectors **+ તેના authorization નિયમો** → Firebase gateways (`CODE_PROGRESS.md`). દરેક પછી `scripts/sandbox_verify` થી test
4. આખો code પછી: build workflow → ભૂલો → ટેસ્ટ

## ✅ OD-12 ઉકેલ (user): આખો code પહેલા, ટેસ્ટ અંતે
- Build: એક workflow, બધા platform + store formats, એક zip (`docs/specs/09`), આખો code પછી
- Testing: બધું બન્યા પછી એક સાથે; ભૂલો ત્યારે સુધારાશે
- ⚠️ જોખમ (સુધારેલું, D-059): pure-Dart ભાગ હવે sandbox માં ચાલે છે, પણ **Flutter UI ભાગ નહીં** → પહેલા build માં UI ની compile ભૂલો આવશે. મિનિટ: ~55–95/run.
- Gate B **user ના "Gate B start" પછી** (હમણાં નહીં)

## (જૂનું) OD-12 વિકલ્પો
- (a) **ભલામણ:** storage reset પછી *manual-only* debug-APK workflow (artifact 1 દિવસ, ફક્ત જરૂર પડે ત્યારે)
- (b) કોઈના PC પર Flutter સ્થાપી APK બનાવવી
- (c) આખો code પહેલા લખવો, પછી build (ટેસ્ટ વગર ઘણા bugs જમા થાય)

## 🖼️ Icons (2026-10-17)
બધા icons repo માં: app icon (user નો), Android (adaptive/themed/legacy/આકારો/Play), Windows (ico+MSIX), Linux, macOS/iOS (પછી માટે તૈયાર), in-app 67, notification 18 (+status-bar 5 densities). વિગત `docs/ICONS.md`.
## 🌞 સુવિચાર (નવી સુવિધા)
`docs/specs/10_SUVICHAR.md` — કોડ લખાયો, test બાકી.

## જાણીતી ઊણપ (સુરક્ષા) — વધારાની (Batch 6)
- ફાઇલ ફક્ત chat-સભ્યને જ અપાય તે ચકાસણી બાકી (T-28); call invite ની સહી ચકાસણી બાકી (T-29, હવે crypto તૈયાર છે)
- SHA-256 `Hasher` ✅ (Batch 7a); મોટી ફાઇલ માટે streaming hash બાકી

## જાણીતી ઊણપ (સુરક્ષા)
- ✅ સહી ચકાસણી + `SecureSyncStack` (tested). ⚠️ **હજી app `main.dart` માં જોડાયું નથી** (app shell જ નથી), KeyStore adapter નથી, DeviceKeyDirectory pairing થી ભરાતી નથી → **mesh ચાલુ ન કરવું** (D-041). દરેક service એ પહેલા op થી `stack.emitter` વાપરવો (unsigned ops peers નકારે)
- ✅ **T-30** chat/message/poll/ballot/suvichar માટે બંધ (tested). ⏳ member/join/family/election ops: projector જ નથી → default deny; projector લખો ત્યારે નિયમો પણ (guard test ફરજ પાડે છે). મતદાન-બંધ ની તપાસ stamp (લેખક-નિયંત્રિત) પર આધારિત → back-date જોખમ
- ⚠️ T-31 (revoked device back-dating), T-33 (pure-Dart crypto અનઓડિટેડ → Gate D પહેલા libsodium સાથે સરખામણી)
- Private key KeyStore માં રાખવા માટે adapter નથી (હમણાં ફક્ત interface + test memory store)
- Repositories ફક્ત memory માં (drift/SQLCipher પછી)

## Icons ની નોંધ
- ChatGPT-pack ના icons ~120px થી મોટા કરેલા (soft) અને AI-હક ચકાસ્યા નથી (`docs/ICONS.md §5`).
- Binary zip = repo માં બમણી જગ્યા; આ zip ~13 MB. ભવિષ્યમાં icons ફરી zip માં ન મોકલવા (ફક્ત જરૂર પડે તો).

## Known limits
Windows/Linux/Android ત્રણે પર test phone થી શક્ય નથી → "built, untested". iPhone/Mac સભ્યો જોડાઈ શકશે નહીં (સ્પર્ધકોમાં mixed-device વખણાય છે → નબળાઈ).
