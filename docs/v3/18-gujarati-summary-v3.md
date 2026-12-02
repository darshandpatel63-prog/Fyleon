# ગુજરાતી સારાંશ, રાઉન્ડ 2

તારીખ: 2026-10-18. વિગતવાર યોજના અંગ્રેજીમાં `docs/v3/` ની બીજી ફાઈલોમાં છે.

## તમે જે માંગ્યું અને મેં કેવી રીતે સમાવ્યું
1. **આપમેળે ફરી જોડાણ:** ડિવાઈસ બંધ થાય કે restart થાય તો "Away" ગણાય, કપાય નહીં; ચાલુ થતાં આપમેળે જોડાય. કનેક્શન ફક્ત તમે એપમાંથી Disconnect કરો ત્યારે જ તૂટે (ફાઈલ 02).
2. **Disconnect:** દરેક ડિવાઈસનું અલગ, એક બટનથી બધા, અને ટિક કરીને પસંદ કરેલા ડિવાઈસ.
3. **નામ:** દરેક ડિવાઈસને તમારા ફોનમાં તમારું **નિકનેમ** આપી શકો. ડિવાઈસનું **પ્રોફાઈલ નામ, પ્રકાર, મોડેલ** બીજું કોઈ બદલી શકે નહીં.
4. **પરમિશન:** પહેલાં સામાન્ય ટેમ્પ્લેટ બનાવો, પછી દરેક ડિવાઈસમાં અલગથી બદલો. "Inherited" અને "Overridden" ના ચિહ્ન દેખાશે.
5. **UI:** ઊપસેલા 3D બટન (keycap), નવી "Orbit Dial" મેનુ, ઘણી એનિમેશન અને 8 થીમ. રિમોટ સ્ક્રીન પર કોઈ ભારે ઇફેક્ટ કે જાહેરાત નહીં (ફાઈલ 03).
6. **સેટઅપ સ્ક્રીન:** ભાષા, ડિવાઈસ નામ, થીમ, એપ લોક, પરવાનગી, પહેલું ડિવાઈસ જોડવું, ટૂંકી ટૂર, વૈકલ્પિક લોગિન (ફાઈલ 04).
7. **પ્લાન:** Free, Premium, Premium+, Ultra Premium+. દરેકમાં શું મળે તે ટેબલમાં છે. **સિક્યુરિટી કદી પેઇડ નહીં.** Premium બટન **બંધ** રહેશે, કોડ લખાયેલો હશે; એપ પૂરી થાય પછી તમે ચાલુ કરશો (ફાઈલ 05).
8. **જાહેરાતો:** AdMob ની બધી 6 પ્રકારની જાહેરાત, દરેકની જગ્યા અને મર્યાદા સાથે. **રિમોટ સેશનમાં કદી નહીં** (ફાઈલ 06).
9. **લોગિન અને પેમેન્ટ:** Google અને ઇમેઇલ-પાસવર્ડ, ઇમેઇલ વેરિફિકેશન ફરજિયાત, Razorpay, પેમેન્ટ હિસ્ટ્રી યુઝર અને Firebase બંનેમાં, બીજા ડિવાઈસ પર સબ્સ્ક્રિપ્શન મળે (ફાઈલ 07).
10. **4 સ્તરનું લોક:** (1) નંબર ચાવી, (2) બાયોમેટ્રિક A, (3) સમીકરણ + બાયોમેટ્રિક B, (4) પેટર્ન ચાવી. ચાવી સર્વર આપે, ડિવાઈસ-અને-એકાઉન્ટ સાથે બંધાયેલી, સમય પૂરો થતાં આપમેળે બંધ, કોપી કામ ન કરે (ફાઈલ 08).
11. **તમારું કંટ્રોલ સેન્ટર:** કિંમત, નવા પ્લાન, બધા સ્વિચ, નોટિફિકેશન, ગ્રાફ અને યુઝરની વિગતો Firebase માંથી (ફાઈલ 09). વેબ સાઈટ બનાવી નથી.
12. **ગેમ કંટ્રોલર 🎮:** ફોન બને જોયસ્ટિક-બટન, સ્ક્રીન કમ્પ્યુટર પર. ફ્રી ફાયર/BGMI જેવી ગેમ માટે ખાસ ટેમ્પ્લેટ, તમે જાતે લેઆઉટ બદલી શકો. કોઈ ચીટ ફીચર નહીં (ફાઈલ 10).
13. **ભાષાઓ:** સુરક્ષા માટે **Rust**, UI માટે **Flutter**, Android માટે **Kotlin**, Apple માટે **Swift**. Python, Godot, React નો ઉપયોગ નહીં (કારણ ફાઈલ 11 માં).
14. **ફક્ત GitHub Actions થી બિલ્ડ:** હમણાં માત્ર એક જ વર્કફ્લો (zip ખોલીને ફાઈલ ગોઠવે, પછી zip ડિલીટ).
15. **નામ:** નવું નામ **Setuvyom (સેતુવ્યોમ)**. હજી ટ્રેડમાર્ક સર્ચ તમારે કરવાની છે (ફાઈલ 13).
16. **લાઇસન્સ:** કડક `LICENSE.md` બનાવ્યું. પણ યાદ રાખજો: લાઇસન્સ ફક્ત **કોડ અને લખાણ** બચાવે, **વિચાર** નહીં. રિપો **Private** કરવી સૌથી મોટી સુરક્ષા છે.
17. **ડેવલપર લિંક:** D.D. Tech Labs ની વેબસાઈટ About માં ઉમેરી (ફાઈલ 15).

## સાચી વાત (જે તમને ગમે નહીં પણ જરૂરી)
- **GitHub storage આવતા મહિને reset નથી થતું.** minutes reset થાય, storage નહીં. જૂના artifacts ડિલીટ કરવા પડશે.
- **AdMob ફક્ત Android અને iPhone માં** ચાલે. લેપટોપ, ટીવી, ઘડિયાળમાં નહીં.
- **Razorpay** Google Play ના નિયમમાં જોખમ લાવી શકે. Play પર Google Play Billing વાપરવું સલામત.
- **Firebase Spark** (ફ્રી) માં સર્વર કોડ ચાલતો નથી; પેમેન્ટ ચકાસવા Blaze (કાર્ડ સાથે, ફ્રી ક્વોટા રહે) અથવા બીજું ફ્રી હોસ્ટ જોઈએ.
- **"તોડી ન શકાય" લોક શક્ય નથી.** અમે તોડવું મોંઘું અને ટૂંકજીવી બનાવીએ છીએ.
- **iris/fingerprint** અલગ-અલગ ફરજ પાડી શકાતું નથી; બે અલગ બાયોમેટ્રિક પ્રોમ્પ્ટ રાખીશું.
- ટેસ્ટ માટે તમારી પાસે ફક્ત એક Android ફોન છે, એટલે બાકીના ડિવાઈસ "બન્યા પણ ટેસ્ટ નથી થયા" એમ લખાશે.

## તમારે નક્કી કરવાનું (ફાઈલ 16)
રિપો Private કરવી? Firebase માં કાર્ડ આપવું (Blaze) કે બીજું ફ્રી હોસ્ટ? નામ Setuvyom મંજૂર? કાયદેસર માલિકનું નામ અને શહેર? Google Play પર મૂકવું કે ફક્ત APK?

## ઝિપ કેવી રીતે વાપરવી
GitHub માં વર્કફ્લો ફાઈલ **એક વાર હાથે** `.github/workflows/apply-zip-update.yml` નામે બનાવો. પછી ઝિપ main ના root માં અપલોડ કરો. વર્કફ્લો બધું ગોઠવીને ઝિપ ડિલીટ કરી દેશે (સ્ટેપ `docs/v3/12`).

---

## રાઉન્ડ 3 (તમારા જવાબ પછી)
- **રિપો Private:** નક્કી. 
- **ફક્ત ફ્રી:** Firebase **Spark** જ રહેશે, કાર્ડ નહીં. સર્વરનો નાનો ભાગ (પેમેન્ટ ચકાસવું, લોકની ચાવી આપવી) **Cloudflare Workers Free** પર ચાલશે (કાર્ડ વગર, દિવસના 1 લાખ રિક્વેસ્ટ). વિગત: `docs/v3/20`.
- **ફ્રી શું છે:** Firebase Auth, Firestore, Remote Config, Notifications, AdMob, GitHub (private repo), Microsoft Store નું રજીસ્ટ્રેશન, Linux સ્ટોર.
- **ફ્રી નથી (ટાળી શકાય નહીં):** Google Play $25 એક વાર (કાર્ડથી) અને નવા ખાતાને 12 ટેસ્ટર 14 દિવસ; Apple $99 વર્ષે (iPhone અને Mac માટે); Windows ની સહી કરેલી ઇન્સ્ટોલર ફાઈલ માટે પેઇડ સર્ટિફિકેટ (ફ્રી રસ્તો: Microsoft Store).
- **ફ્રી ફેઝ માટે પહેલી રિલીઝ:** Android APK (સીધી), Windows, Linux. `.aab` પહેલા દિવસથી બનશે, Play ખાતું પછી ખોલશો ત્યારે અપલોડ કરી દેવાશે.
- **નામ:** RemoteLinkDesk જ રહેશે. (જોખમ: નામ સામાન્ય છે, એટલે લોગો અને ટ્રેડમાર્ક સર્ચ જરૂર કરજો.)
- **દરેક સિસ્ટમની એક ઝિપ:** અંદર `direct/` (સીધું ચલાવવા) અને `store/` (સ્ટોરમાં મૂકવા). Android માં `.aab` અને `.apk` બંને. Windows: setup.exe, portable, msix. Linux: AppImage, deb, rpm, tar.gz, flatpak, snap. વિગત: `docs/v3/19`.
- **સાચી વાત:** iPhone માં સીધી install ફાઈલ જનતા માટે શક્ય નથી. Mac App Store માં સેન્ડબોક્સને લીધે પૂરું રિમોટ કંટ્રોલ કદાચ ન ચાલે, એટલે Mac ની સીધી (notarized) ફાઈલ મુખ્ય રહેશે.
- **Private repo માં Release લોકો ડાઉનલોડ કરી શકતા નથી,** એટલે ફક્ત ફાઈલો માટે બીજી Public "releases-only" repo (કોડ વગર) વાપરવાનું સૂચવ્યું છે.
- **હજી ખુલ્લા સવાલ:** Android ની સાઈનિંગ ચાવી (Play ને તમારી પોતાની ચાવી આપવી, ભલામણ) અને પેમેન્ટ કયા સ્ટોરમાં કયું.

---

## રાઉન્ડ 4 (એકાઉન્ટ, ઓટો-લિંક, લિમિટ)
- **હમણાં કોડ નહીં:** પહેલાં યોજના પૂરી. મેં લખેલો Rust કોડ પાછો કાઢી નાખ્યો છે, રિપો ફરી ફક્ત `.md` છે.
- **દરેક ડિવાઈસની પોતાની પ્રોફાઈલ:** ફોનમાં લોગિન કરો તો ફોનની પ્રોફાઈલ બને (સબ્સ્ક્રિપ્શન ન હોય તો પણ). એ જ એકાઉન્ટથી લેપટોપમાં લોગિન કરો તો લેપટોપની અલગ પ્રોફાઈલ બને.
- **સબ્સ્ક્રિપ્શન એકાઉન્ટને મળે:** એકાઉન્ટ જ્યાં જ્યાં લોગિન હોય તે બધા ડિવાઈસમાં આપમેળે લાગુ.
- **ઓટો-લિંક:** એક જ એકાઉન્ટના ડિવાઈસ શરૂઆતથી એકબીજા સાથે **Linked**, પણ **બધી પરમિશન બંધ**. તમે દરેક ડિવાઈસમાં અલગથી ચાલુ કરશો. સલામતી માટે નવા ડિવાઈસને જૂના ડિવાઈસે **મંજૂરી** આપવી પડશે (ફક્ત પાસવર્ડ ચોરાય તો કોઈ ઘૂસી ન શકે).
- **લિમિટ:** Free **5**, Premium **11**, Premium+ **18**, Ultra Premium+ **અમર્યાદિત** (25+ ટેસ્ટ; દુરુપયોગથી બચવા 100 નું સેફ્ટી સીલિંગ, તમે બદલી શકો).
- **Free પ્લાન સારો:** 5 ડિવાઈસ, 2 સેશન, 1080p, એર માઉસ, 2 GB ફાઈલ, ગેમ કંટ્રોલર, બધી સિક્યુરિટી, ઓટો-લિંક. વિગત `docs/v3/05` ના "Round 4 matrix" માં.
- **Android ચાવી તમારી પોતાની** અને **Public releases-only repo** મંજૂર. Public રિલીઝ "pre-release" લખાશે, સાથે `TESTED-STATUS.txt` જેમાં શું ખરેખર ટેસ્ટ થયું તે લખેલું હશે.
- **સાચી વાત:** "Linked" નો અર્થ સેશન ચાલુ હોવું નથી, ફક્ત ઓળખાયેલું અને સુરક્ષિત ચેનલ તૈયાર. 25+ ડિવાઈસ માટે બધા વચ્ચે કાયમી કનેક્શન નહીં, જરૂર પડે ત્યારે ખુલે.

---

## રાઉન્ડ 5
- **100 નું સીલિંગ:** ડિફોલ્ટ 100. Ultra Premium+ યુઝર પોતાની પરવાનગીથી વધારી શકે (બાયોમેટ્રિક પુષ્ટિ સાથે, 250, 500, 1000 અથવા પોતાનો આંકડો). સંપૂર્ણ ટેકનિકલ મર્યાદા 1000 (તમે બદલી શકો, કારણ કે ફ્રી ક્વોટા બચાવવો છે). Free, Premium, Premium+ ની મર્યાદા પરવાનગીથી વધે નહીં, નહીંતર પ્લાનનો અર્થ ન રહે.
- **ફક્ત Android નહીં, દરેક સિસ્ટમ:** `docs/v3/22` માં દરેક સિસ્ટમ (Android, iPhone, Mac, Windows, Linux, ટીવી, ઘડિયાળ) માટે સાઈન-ઇન, ચાવી, મંજૂરી, પેમેન્ટ અને સહીનો સમકક્ષ રસ્તો લખ્યો છે.
- **સાચી વાત:** Firebase ની સત્તાવાર SDK Linux માટે નથી અને Windows માટે અધૂરી છે, એટલે ડેસ્કટોપ માટે Firebase ના ખુલ્લા REST માર્ગો Rust કોર દ્વારા વાપરીશું. ટીવી પર ટાઈપ ન કરવું પડે એટલે ફોનથી સાઈન-ઇન (ટીવી કોડ બતાવે, ફોન મંજૂર કરે).
- **તમારા "Ha" ને** ત્રણેય સવાલનો હા ગણ્યો: ઓટો-લિંક ચાલુ, નવા ડિવાઈસને મંજૂરી ફરજિયાત, લિમિટ એટલે નેટવર્કમાં કુલ ડિવાઈસ.
- **નવા સવાલ (ભલામણ સાથે):** ઘડિયાળ લિમિટમાં ગણવી? (ભલામણ: ના, તે ફોનની સાથી છે.) iPhone માટે Apple નો લોગિન નિયમ પછી ચકાસીશું.

---

## રાઉન્ડ 6
- **Firebase માં ફક્ત:** યુઝર એકાઉન્ટ, કોણે કયું પ્રીમિયમ લીધું, ક્યારે પૂરું થશે, અને પેમેન્ટ ની વિગત (સાથે તમારા પ્લાન, કિંમત અને ગ્રાફ માટેના ગણતરીના આંકડા). **ડિવાઈસ વિશે કંઈ નહીં.**
- **ડિવાઈસની યાદી** (પ્રોફાઈલ, પ્રમાણપત્ર) **ડિવાઈસમાં જ** રહે છે અને ડિવાઈસ વચ્ચે સિંક થાય છે. દરેક ડિવાઈસની પોતાની પ્રોફાઈલ અને સબ્સ્ક્રિપ્શન બધે લાગુ, તે પહેલાં જેવું જ.
- **Ultra Premium+:** "25+ (Unlimited)" દેખાશે. અંદર 100 સેટ. **101 મું ડિવાઈસ** જોડાવા જાય ત્યારે યુઝરને તેના પોતાના ડિવાઈસ પર નોટિફિકેશન આવે અને ત્યાંથી જ પરવાનગી આપે. Firebase માં આ આંકડો બદલવાની કોઈ જગ્યા નથી, તમે પણ બદલી ન શકો.
- **સાચી વાત:** ક્લાઉડમાં યાદી ન હોવાથી ઈન્ટરનેટ પરથી નવું ડિવાઈસ જાતે ઘરના ફોનને શોધી ન શકે. એક જ નેટવર્કમાં આપમેળે જોડાય; બાકી એક વાર QR સ્કેન કે તમારા હબ દ્વારા.
- **સાચી વાત 2:** સર્વર ડિવાઈસ ગણતું નથી, એટલે અજાણ્યા લોકો એક પેઇડ એકાઉન્ટ વહેંચે તો પકડાય નહીં. જોઈએ તો પછી ઓપ્શનલ "હેશ કરેલી ગણતરી" ઉમેરી શકાય (ડિફોલ્ટ: ના).
- **જૂનું લખાણ સુધાર્યું:** README અને BLUEPRINT માં "ફોન અને લેપટોપ" ફક્ત ઉદાહરણ છે, બધા ડિવાઈસ માટે છે એમ લખ્યું.
- **કોડ:** તમે ઝિપ લાગુ કરીને ફરી **Start** કહેશો ત્યારે જ શરૂ થશે.


## Round 7 (2026-10-29)

- Nava feature: computer na mouse ane keyboard thi connected phone/tablet pan chalshe, ane tena thi phone ni game pan ramai shakshe (G56, G57). Detail: `27-pc-input-to-phone-and-game-keymap.md`. Abhi **Planned** chhe, kaam baki.
- iPhone/iPad ne bahar thi control kari shakay nahi; Android ma control path (debugging helper ke Accessibility) jaruri chhe. Accessibility ni permission mate tamari manjuri joiye (D-05).
- Jya sudhi full release app nahi bane tya sudhi APK/build nahi. `build.yml` tame delete karo chho (D-40).
- D-38 tamari manjuri vagar planner e nakki karyu: pehla debugging helper; Accessibility haju umerelu nathi, tena mate tamari spasht manjuri joiye (D-05).
- ci-check #5 lilo: badha 9 crates pass, crypto 16 tests. QR handshake have **Tested**. QR no content format ane aakho flow test umerya (Built-untested, aagla ci-check ma khabar padse). QR image, camera scan, invite link, short code haju baki.
- Navu crate `shared/session`: auto-reconnect (1, 2, 4 ... 300 sec), user disconnect pachhi koi pan rite pachhu nahi joday, resume ma adhikar vadhe nahi. Hale **Built-untested**; ci-check round 8 ane 9 par haju chalavyu nathi.
- ci-check #6 lilo: QR format, aakho QR flow ane `shared/session` have **Tested**. Navu: private discovery (`shared/discovery`, tag 5 minute ma badlay, strangers ne kain samjay nahi) **Built-untested**. Ek ghat mali: **pair secret haju banto nathi** (D-41). `Cargo.lock` haju commit nathi.
- ci-check #7 lilo: private discovery have **Tested**. Pair secret (D-41) banyu: pairing pachhi 32 random byte encrypted channel ma ek j var jay, print thay nahi, biji var maage to refuse. **Built-untested**. `Cargo.lock` haju commit nathi (trij var kahyu).
- ci-check #8 lilo: pair secret **Tested**. Transport mate `28-transport-options-d43.md`: salaah chhe QUIC library (quinn) pipe tarike, ane aapnu Noise channel andar. Tamari haa joiye; pehla `Cargo.lock` commit karo.
- Tame "je saru lage te kar" kahyu: D-43 me nakki karyu (QUIC library pipe, andar Noise). Pehla `shared/networking` banavyu (koi navi library vagar): bytes andar-bahar, handshake, session. **Built-untested**. Library adapter `Cargo.lock` pachhi.
- ci-check #10 lilo: `shared/networking` **Tested**. D-44 nakki (Rust ne Flutter sathe jodvanu): flutter_rust_bridge v2, secrets Rust ma j rahe. Pehlo bhag `app/rust` banavyo (QR scan pachhi "aa device sathe pair karvu?" screen no data, secret vagar). Build band chhe, etle glue haju check nathi thato.
- ci-check #11 lilo: `app/rust` pehlo bhag **Tested**. Navu: QR pairing ni aakhi prakriya (invite, scan, 6 ank, pair secret, pair save) app-core ma banavi; be core fakat bytes ni len-den kare chhe. **Built-untested**. Host no attempt limiter haju joDyo nathi (R-45).
- ci-check #12 lilo: QR pairing ni aakhi prakriya **Tested** (8 test). Navu: host par 3 khota prayatna pachhi QR nasht ane 60 sec lock (R-45 band). **Built-untested**. `Cargo.lock` haju commit nathi (aatmi var).
- ci-check #13 lilo: attempt limiter **Tested**. Navu: pair ni yadi (`roster.rs`): naam, sthiti, auto-reconnect, pause, disconnect/block (chavio delete), forget. Blocked device farithi pair nahi thay. **Built-untested**. Cargo.lock: test ni yadi nahi, "One-time step" vala box copy karvo; summary ma have spasht dekhase.
- ci-check #14 lilo: pair yadi **Tested**. Tame `Cargo.lock` commit kari dIdhu (R-36 band, tame saru karyu!). Navu: TCP adapter (navi library vagar) ane aakhu QR pairing sachha TCP socket par (be thread). **Built-untested**. Have navi crate/library umervi hoy to Cargo.lock ma pan umervu pade.
- ci-check #15 lilo: TCP adapter ane TCP par QR pairing **Tested**. Navu: QUIC adapter (`shared/quic`, alag crate, potano Cargo.lock) **Built-untested**. Bahar no TLS badha certificate swikare chhe (jaan-bujhine), suraksha andar na Noise channel par aadhar rakhe chhe. CI ma "One-time step: shared/quic/Cargo.lock" box aave to copy karvu.
- ci-check #16 lilo: QUIC adapter pahelij var ma compile thayo ane 4/4 test pass (**Tested**). Navu: pairing pachhi QR vagar fari jodavu (`connect.rs`): jo device list ma na hoy, chavi na hoy, chavi badlai hoy, ke Paused/Disconnected/Blocked hoy to refuse. **Built-untested**. `shared/quic/Cargo.lock` haju commit karvanu baaki chhe.
- ci-check #17 lilo: QR vagar fari jodavu **Tested**. Tame puchyu "biju kai nathi karvanu?": jawab `docs/v3/30-remaining-work-and-order.md` ma. Navu: `shared/input` (PC na mouse/keyboard thi phone ni game, G56/G57 no core logic) **Built-untested**. Screen sharing, audio, app screens, ads haju baki; teno rokavo build bandh hovo (D-40).
- ci-check #18: `shared/input` **Tested** (17 test). QUIC lock tame `cargo.lock` (nana "c") naam thi commit kari - content sachu, naam khotu; zip ma sachu `Cargo.lock` chhe, nana "c" vali file delete karjo. Navu: `shared/media` (screen sharing no logic: video packet, frame joDvu, bitrate) **Built-untested**.
- ci-check #19: `shared/media` **Tested** (21). Navu: app-core ma **engine** (`engine.rs`): events aave ane commands nikle (fari jodo, nakaro, indicator). Power cycle ma auto reconnect, peer dekhay to turant try, network bandh hoy to try nahi. **Built-untested**.
- ci-check (2026-11-17, tame result paste karyo): badha **266 test pass** (workspace 262 + quic 4), 0 fail. App-core **engine** (10 test) have **Tested**. Nana "c" vali `shared/quic/cargo.lock` haju repo ma chhe (be file sarkhi chhe): delete karjo. Build workflow chalu karvano sawal haju khullo (D-40). Aa round ma navo code nathi lakhyo.
- (2026-11-18) Navu: **file transfer session** (`shared/xfer`, doc `docs/v3/31`). Be bajuni logic: Sender ane Receiver. Receiver badhi checks kare (naam, size, jagya, executable ne bije tap) pachhi j file lakhe; hash match na thay to te file delete. Rust ma 41 test lakhya chhe, pan haju **Built-untested** (compile nathi thayu), Python model na 40 test pass chhe. ci-check thi khabar padshe. Nana "c" vali `cargo.lock` delete thai gai chhe.
- (2026-11-18) ci-check result: **file transfer session pass thayu**: `rld_xfer` 4 ane `xfer_flow` 37 test pass, kul **307 test pass**, 0 fail. Pehla j try ma compile thayu. Have `shared/xfer` **Tested in CI** (matra logic; phone par nathi).
- (2026-11-18) Navu: **clipboard session** (`shared/clipsync`, doc `docs/v3/32`). Sensitive item kyarey jaato nathi; sambhalvano niyam: mode, size, valid text, ane 10 sec ma 10 item ni speed limit. Rust ma 28 test lakhya chhe, pan haju **Built-untested**; Python model na 27 test pass chhe. ci-check thi khabar padshe.
- (2026-11-18) ci-check #22 **PASS**: clipboard session pass thayu (workspace PASS, Python 190 test PASS). Pratyek crate nu ginti screenshot ma dekhatu nahotu. Free build workflow shu chhe teni samaj: `docs/v3/33-free-build-workflow-options.md`.
- (2026-11-18) Owner nirnay **D-45**: Android ane Windows banne build workflow chalu. Manual button, free, Actions artifacts vagar; result GitHub **Releases** ma (dar system ni ek zip: `direct/` ane `store/`). Windows ni juni build ni 22-byte khali zip no bug sudharyo. Workflow file `build.yml` tamare hathe GitHub ma ('Add file') nakhvi padshe. Haju app Rust logic vaparti nathi, etle be device connect karva mate **bridge** no step aavshe: `docs/v3/34`.
- (2026-11-18) Navu feature: **pehlu sachu connection**. App ma ab demo cards nathi; 'Add a device' thi be device ek j Wi-Fi par joday (invite text copy-paste, 6 ank saras jova), pachhi Connect ane Ping. Rust nu **C interface** (`app/ffi`) banavyu (D-46: flutter_rust_bridge ni jagya e nanu hath-lakhelu interface, koi navo package nahi). Badhu **Built-untested**: Rust ane Dart haju compile nathi thayu. Ek phone ekla ma matra 'Show my invite' dekhay chhe; pairing mate bijo device (Windows laptop) joiye. Doc: `docs/v3/35`.
- (2026-11-18) ci-check #23: Rust **pehla j try ma compile thayu**. Python badhu pass. `rld-ffi` na 4 test fail: 3 mara test-helper ni bhool, 1 sacho bug ('Forget' navi pair karel device par kam nahotu karatu). Banne sudharya, haju fari chalavya nathi. Summary ma have panic no sandesh pan dekhashe.
