# Name, licence and copy protection (G27, G30)

> Not legal advice. A lawyer who knows Indian IP law should review the licence and the trademark steps before release (decision D-11).

## 1. The name

**Current name: RemoteLinkDesk.** Assessment:

- It is **descriptive** (remote, link, desk), which makes it hard to protect as a trademark and easy to collide with other products.
- "Desk" is the ending of well-known remote-desktop products, which invites confusion complaints.
- Recommendation: **choose a new, coined name**.

### Proposed name: **Setuvyom** (સેતુવ્યોમ)

*Setu* = bridge, *vyom* = sky: "a bridge in the sky" for devices that connect everywhere. Short, pronounceable in Gujarati, Hindi and English, no meaning of its own in English.

Indicative check done 2026-10-18 with a web search for the exact word and the word alone: **no matching app, company or website was found** in the results. This is **not** legal clearance: search engines miss trademark filings and store listings.

Backup candidates, also with no exact match found in the same quick check: **Orbivane**. A third candidate, **Zynkora**, was rejected because a similar-sounding "Zynk" brand already exists.

### Steps before locking the name (owner)

| Step | Where |
|---|---|
| Trademark search, classes 9 (software), 42 (software services), 38 (communications) | Indian trademark registry public search, plus global databases |
| Play Store and App Store name search | Both stores |
| Domain and social handles | Registrar, GitHub, X, YouTube |
| GitHub and package-name search | GitHub, pub.dev, crates.io |
| File a trademark application once the name is final | Indian registry (a lawyer or the owner) |
| Check a Gujarati/Hindi meaning issue | Native speaker review |

### How the rename is handled in the repo

Nothing is renamed yet. The documents keep **RemoteLinkDesk** as the working name. When the owner approves the new name: add a `BRAND.md`, rename the product in the UI strings and store listings, and rename the GitHub repository (GitHub keeps redirects). The official-repository rule in `BLUEPRINT.md` section 30 must be updated at that moment.

## 2. Licence

A new root file [`LICENSE.md`](../../LICENSE.md) was written: **proprietary, all rights reserved**, with these protections:

| Clause | Purpose |
|---|---|
| No permission to copy, modify, fork, redistribute, sell or host | Blocks reuse |
| Reading in the repository is allowed only to review it | Public-by-mistake exposure does not grant reuse |
| No building derivative apps; no reuse of designs, texts, architecture documents | Covers the written plan too |
| No reverse engineering to defeat licensing, payment, the lock or security | Matches the premium lock |
| No use as training data or for scraping into AI/ML models | Modern copying route |
| Forks created by GitHub's own features grant **only** the right to view | Public repos can be forked by anyone under GitHub's terms; the licence limits what the fork may do |
| Termination, injunction and governing-law placeholders | Needs the owner's legal name and city |
| Third-party components keep their own licences (see future `NOTICE.md`) | Compliance |

Placeholders to fill: **legal owner name**, **address/city for courts**, **contact email**.

## 3. What a licence can and cannot do

| Wish | Reality |
|---|---|
| "Nobody may copy my **idea**" | Copyright protects **expression** (code, text, design), not ideas. Ideas are protected only by secrecy, by patents (slow, costly, uncertain for software) or by being first and best |
| "Nobody may copy my code if the repo is public" | The licence makes copying **illegal**, but cannot make it **impossible**. Anyone can read a public repo, and GitHub's terms allow viewing and forking public repos |
| "Stop copies after they happen" | Possible by takedown notices to GitHub and stores, and by legal action, with evidence |

## 4. The practical protection stack

1. **Make the repository private now.** This is the strongest protection and costs nothing. The v2 and v3 documents describe security and anti-piracy design; a public repo would show attackers the plan. (Trade-off: private repos use the 2,000 free Actions minutes instead of unlimited public minutes; see [11](11-stack-languages-github-actions.md).) Decision D-13.
2. Keep **secrets out of the repo** always (keys, Firebase service accounts, Razorpay secrets, signing keys).
3. Keep the **most sensitive** designs (exact lock parameters, secret rotation runbook) in a **private** place, not here. This repo documents the design, not the secrets.
4. Add the **copyright header** to every future source file: `Copyright (c) <year> <owner>. All rights reserved. See LICENSE.md.`
5. Keep dated evidence: Git history, release tags, signed releases.
6. Register the **trademark** and consider copyright registration for evidence.
7. Use a **release signing identity** so only your builds are trusted by peers (peer verification in [08](08-premium-lock-four-layer.md)).
8. Add a **responsible-disclosure policy** (`SECURITY.md`) and a **takedown plan** for stores and GitHub.
9. For the idea itself, share the product only after launch; use an NDA with anyone who sees the plan before that.

## 5. Open items for the owner

Legal owner name (individual or "D.D. Tech Labs"), city for court jurisdiction, contact email, final name.

## Round 3 update (2026-10-18): name decision

The owner decided to **keep RemoteLinkDesk**. Setuvyom is no longer proposed; it stays on file only as a reserved alternative. Because the name is descriptive and ends in "Desk", the risks in section 1 are **accepted by the owner**. Cheap protections to do anyway: a distinctive logo and visual identity, a domain check, a quick trademark search before the store listing, and consistent use of the name in the licence ([../../LICENSE.md](../../LICENSE.md)). No rename work is needed in the documents.
