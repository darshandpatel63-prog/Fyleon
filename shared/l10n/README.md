# shared/l10n

Interface text in **Gujarati, Hindi and English** as Flutter-style `.arb` files
(`app_gu.arb`, `app_hi.arb`, `app_en.arb`). 66 entries cover the first-run screens,
device states, disconnect and permission messages, the anti-scam warning, the security
health message, plan names and limits (including "25+ (Unlimited)"), the Ultra
permission step, mandatory camera, microphone and screen indicators, ads label and
file-transfer warnings.

Rules: every language has the same keys and the same `{placeholders}`; Gujarati and
Hindi text must really use their own letters. Check with
`cd tools/l10n-check && python3 check.py && python3 -m unittest -v test_check`.

**Honest note:** the Gujarati and Hindi were written by an AI assistant. A native
reader (the owner for Gujarati) must review every line before release; the checker
proves structure, not wording quality.

Adding a language: copy `app_en.arb`, translate, add the code to `tools/l10n-check/check.py`.
