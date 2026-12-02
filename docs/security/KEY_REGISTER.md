# KEY REGISTER (v0.1) — કોઈ key ની કિંમત નહીં
Algorithms (D-054, 2026-10-22): `cryptography` 2.9.0 — **Ed25519** (K-01/K-03 સહી; private = 32-byte seed, KeyStore alias `k03.member_signing`; સંગ્રહ = OS secret store, `flutter_secure_storage` 11.2.0, fail-closed, D-075), **XChaCha20-Poly1305** (sealing, random 24-byte nonce), **SHA-256** (ફાઇલ hash). કોઈ custom crypto નહીં.
હજી બાકી: KeyStore adapter (Keystore/DPAPI/Secret Service), K-02 family root key + recovery phrase, K-05 SQLCipher key, X25519 key agreement (chat session keys).

| ID | હેતુ | ક્યાં | Owner | Rotation | Revoke | Recovery |
|---|---|---|---|---|---|---|
| K-01 | Device identity key | Android Keystore / Windows DPAPI / Linux Secret Service | device | device બદલાય ત્યારે | family માંથી remove | નવો device pairing |
| K-02 | Family root key | દરેક સભ્યના device (wrapped) | family | સભ્ય remove/સંદિગ્ધ | rotate + નવું epoch | recovery phrase/બીજો device |
| K-03 | Member signing key | device | member | વાર્ષિક/સંદિગ્ધ | Head remove | pairing |
| K-04 | Chat session keys | protocol મુજબ | peers | protocol | — | — |
| K-05 | Local DB key (SQLCipher) | Keystore wrapped | device | device | wipe | restore from peer |
| K-06 | Bridge keys (family↔family) | અલગ | બંને Heads | leave વખતે | leave | નવું Bridge |
| K-07 | User recovery phrase | **user પાસે** | user | — | — | કોઈ બીજો રસ્તો નહીં (પ્રામાણિક) |
| K-08 | Android upload/signing key | Play App Signing + upload key offline | user | — | Play support | Play reset process |
| K-09 | Windows code-signing cert | (પછી) | user | cert expiry | CA | CA |
| K-10 | Firebase config | repo (public ID, secret નથી) | — | — | — | — |
| K-11 | Entitlement signing key | **⏸OD-10** | server | — | — | — |
| K-12 | Firebase service account | **નથી** (client માં ક્યારેય નહીં) | — | — | — | — |
Calendar: દર ક્વાર્ટરમાં expiry/rotation તપાસ. કોઈ એક વ્યક્તિ પાસે બધી keys નહીં (user એક હોવાથી **જોખમ**: recovery phrase સુરક્ષિત).
