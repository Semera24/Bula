# Plan: adopting the Weraje Ale handover in Bula (for owner review)

Status: owner accepted §3's recommendations on 2026-12-21 (D-35). **W1, W2 and W3 done** (`apps/cloud`, see PROGRESS; W3 as server-rendered pages, D-36 accepted); **W4 done** except the Docker build itself, which first runs on the VPS (`docs/DEPLOY.md`). Next: H, hosting day (owner).
Source: the owner's handover note "Weraje Ale → Bula", and Weraje Ale's repo
at fb2becd, which I read only and did not change: `web/server/telebirr.js`,
`web/server/app.js` (pay and delete-account parts), `web/README.md`,
`app/android/app/src/play/AndroidManifest.xml`, `app/lib/store.dart`,
`docs/HOSTING-BRIEF.md`, `docs/GOOGLE-PLAY-PLAN.md`.

## 1. What applies to Bula

| Handover item | Bula | How |
|---|---|---|
| Shared VPS, Docker Compose + Caddy, subdomain per app | **Yes** | Bula ships as a container image plus a compose service (API + PostgreSQL 17) and a Caddy site block, ready to sit beside Weraje |
| Bula on PostgreSQL | **Yes, already** | `db/postgres/0001`–`0003` are generated from `hub_core` and tested on real PostgreSQL 17 |
| Daily off-server backups (B2 or R2) | **Yes** | nightly `pg_dump`, encrypted, copied off the server, plus a restore test (D-22 already says "backup is not sync") |
| SSH key only, owner keeps root | **Yes** | hosting-day checklist |
| One Play account, separate listing | **Yes** | privacy policy URL, `/delete-account` page, Data safety, content rating, closed testing |
| Food paid in the app = physical goods, no Play Billing | **Yes** | telebirr, CBE and others for food stay as designed (P-05) |
| Owner subscription = digital, so no prices or pay links in the Play build | **Yes** | the Play build only accepts an activation code; owners pay on the website |
| Own telebirr receipt check for the subscription (`/pay`) | **Yes, reuse the logic** | port `telebirr.js` (parse, check, fetch with a 60 s timeout) to the Bula API with the same tests, using made-up receipts only |
| Office phone forwards company SMS | **Yes, shared** | Guangut's one office phone can serve both apps; Bula's server only needs the same `/api/office/sms` endpoint, or reads Weraje's (to decide) |
| Chapa and other providers switchable later | **Yes** | same "providers" admin pattern; keys server-side and write-only |
| Receiver name and number only in admin settings | **Yes** | never in code or tests |
| Public repo: no real names, numbers, balances, transaction numbers | **Yes, already a rule** (D-08 and CLAUDE.md) | plus a scan of the staged diff for personal data before each commit |
| Never log SMS text, names or amounts | **Yes, stricter already** | Bula never stores raw or masked SMS bodies |
| **Keep data 90 days, then delete** | **No, adapt** | Bula is bookkeeping: sales, payments and expenses must be kept for the legal period, to be set with the accountant (R12, D-10). 90 days fits only working data: payment-matching leftovers, office SMS, logs, deletion-request phone numbers |
| Delete account (Play) | **Yes, adapted** | a staff member or guest can be deleted. A café owner's request deletes the account and personal data, but the café's financial records are kept for the legal period, and the page says so |
| RECEIVE_SMS only, with a disclosure screen first | **Yes** for the payment phone | same "SMS-based money management" exception as Weraje; Google may refuse it (D-32) |
| Store and direct builds | **Only if needed** | Bula has no in-app updater now. A `BULA_STORE=play` build is still useful to hide subscription prices, and maybe to leave out the SMS receiver (§3 Q5) |
| No demo data in the real build | **Yes** | today `apps/prototype` is all demo. The real build reads the hub; demo only with `--dart-define=BULA_DEMO=true` |
| Settings: only what is needed | **Yes** | at the app ↔ hub wiring step |
| About: version, developer, email, privacy, licences, no AI mentions | **Mostly done** | About already has the logo, version, developer and email. Add the privacy policy link and the licences page. No AI or vendor names are in the app text (checked) |
| Profile photo | **Later, optional** | staff photo on the login tiles, after pilot features |

## 2. Recommended order of work

The handover order is: web real-use ready, then hosting, then Play. That fits
Bula, with one difference: Bula's web side is only useful once the café's hub
can send data to it. So W1 includes the sync endpoint that `hub_core` already
has tested (`CloudIngest`).

| Step | What | Done when |
|---|---|---|
| **W1** Cloud API | `apps/cloud`: health, settings from env (`DATABASE_URL`, `PUBLIC_URL`, …), migrations on start, `POST /sync` wrapping `CloudIngest`, tenant RLS role, owner web sign-in (password + session, BULA-403) | tests against local PostgreSQL: sync parity, tenant isolation, sign-in lockout |
| **W2** Public pages + subscription | landing, `/privacy` (en/am), `/delete-account` + admin "deletion requests", `/pay` with the telebirr receipt check, activation codes, waiting payments re-checked every 5 min and flagged after 24 h, admin approve or reject, settings page for the receiver name and number | tests with made-up receipts only; no network in tests |
| **W3** Owner web dashboard | Flutter web reading the cloud: today, payments, approvals (read-only first), staff list | the dashboard numbers equal the hub's for the seeded café |
| **W4** Packaging | multi-stage Dockerfile (Dart AOT, small image), `compose.yaml` service (`bula-api`, `bula-db`), Caddy snippet, nightly encrypted `pg_dump` and off-server copy, `docs/DEPLOY.md` | the image builds and runs, and a restore of the backup works |
| **H** Hosting day | owner buys the VPS and domain. Then: SSH key, firewall (22/80/443), compose up, HTTPS, **check the telebirr receipt page is reachable from the VPS**, test a backup restore | `https://bula.<domain>/health` is green |
| **P** Play closed testing | Play build: activation code only, no prices; SMS disclosure screen; privacy and delete links in About; Data safety answers; real build without demo data | closed testing track live |

After these steps, the remaining app work (app ↔ hub database wiring, then
Phase 3 shifts and cash, the SMS payment phone) continues as in the roadmap.

## 3. Decisions the owner must make first

1. **Host.** D-26 chose a Zergaw Cloud Server. The handover chooses one
   Contabo VPS 4 shared with Weraje (~€5/month, Germany). Recommendation:
   **Contabo, shared**. It is one server to look after, and the price is
   known. Zergaw stays the in-country option if the data-law answer
   (Proclamation 1321/2024) requires hosting in Ethiopia. This replaces
   D-26's host but not its PostgreSQL.
2. **API language.** D-04 said PHP; D-27 (open) proposes Dart; Weraje's
   server is Node. Recommendation: **Dart (approve D-27)**. Bula's money,
   rules, schema and sync code are already Dart and tested. In PHP or Node
   they would be a second copy that can drift from the first. Only the
   telebirr checker (about 260 lines) would be ported from Node to Dart,
   with its tests.
3. **Docker on this laptop.** Building images here needs Docker Desktop
   (600 MB or more, plus WSL2), so it needs your approval. Without it, I
   write the Dockerfile and compose file and test the server directly with
   `dart run`. The image is then first built on the VPS on hosting day.
   Recommendation: **no install now**.
4. **Office phone.** Should Bula's subscription payments go to the same
   company telebirr number as Weraje's? If yes, the server has to tell the
   two apps' payments apart, for example by plan price or by the payment
   reason. Please choose.
5. **Play and SMS.** The café payment phone needs RECEIVE_SMS, and Google
   may refuse it.
   - Option (a): ask for the "SMS-based money management" exception, as
     Weraje does.
   - Option (b): the Play build leaves the SMS receiver out. The payment
     phone app is then installed by Bula staff over USB, or sent through
     managed devices (D-32).

   Recommendation: **(b) for closed testing, and try (a) later**. Then the
   Play review of the main staff app does not depend on the SMS decision.
6. **Retention.** Confirm that financial records are kept for the period
   the accountant sets, not 90 days, and that a deletion request does not
   remove them.

## 4. Approvals this plan will need (none requested yet)

- Buying the VPS and domain (owner); creating the Google Play account ($25)
  and a Backblaze B2 or Cloudflare R2 bucket (owner).
- Any new Dart packages for the API (for example `shelf` and `postgres`).
  I will list their names and sizes first.
- Docker Desktop, only if you choose it in Q3.
- Pushing each step to the public repo.

## 5. Risks

- The telebirr receipt page is unofficial. If it changes or blocks the
  VPS, payments wait for the office phone or an admin; nothing is approved
  on a guess.
- Hosting in Germany may conflict with the data law; ask the lawyer before
  real cafés sign up.
- Google may refuse the SMS exception (Q5).
- One shared server is one point of failure for both apps. Daily off-server
  backups and a tested restore keep that recoverable.
