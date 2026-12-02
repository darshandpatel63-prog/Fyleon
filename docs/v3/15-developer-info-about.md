# Developer info and About screen (G29)

The owner's developer site, read on 2026-10-18: **D.D. Tech Labs** — "Digital products, thoughtfully built." An independent studio with a products list, a books library, a creator portfolio, and privacy, terms and contact pages.

| Item | Value |
|---|---|
| Studio | D.D. Tech Labs |
| Website | https://dd-tech-labs-hub.vercel.app/ |
| Privacy Policy | https://dd-tech-labs-hub.vercel.app/privacy.html |
| Terms of Use | https://dd-tech-labs-hub.vercel.app/terms.html |
| Contact / Support / Business | https://dd-tech-labs-hub.vercel.app/contact |
| Creator portfolio | https://darshandpatel63-prog.github.io/Code-by-D-D-Patel/ |

## About screen (inside Settings)

1. App name, version, build, release channel, Security Health score shortcut.
2. **Developer**: D.D. Tech Labs with a 3D "Visit website" key, plus Privacy Policy, Terms of Use and Contact keys. Links open in the **external browser** with a confirmation, so the app itself stays non-web (G28).
3. "More from D.D. Tech Labs": a short native list (name and one line per product) controlled by Remote Config, linking to the site. This is the **house promotion** used on devices without AdMob ([06](06-ads-admob-plan.md)).
4. Open-source and third-party notices, licence summary ([../../LICENSE.md](../../LICENSE.md)).
5. Report a problem, request data deletion, rate the app.
6. Security contact and disclosure policy link.

## Rules

- Links are **allow-listed** domains from config; no arbitrary URLs from notifications.
- The site's privacy policy and terms must be **updated** for this app before release (Firebase, AdMob, Razorpay, the data map in [14](14-privacy-security-amendments.md)).
- App-ads file hosted on the same site ([06](06-ads-admob-plan.md)).
- A public **account deletion request page** on the site (store policy).
- The site lists this app in its catalogue once public.
