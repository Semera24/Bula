# Bula Phase 0 — SMS payments, Weraje Ale reuse, providers and policy

## 1. Weraje Ale inspection (read-only)

Path: `C:\Users\yonas\TheProject\GuangutBookKeeping` (latest commit `c8b9c98`,
about 40 uncommitted changes in progress). Nothing was modified, built or run
there; its tests were **not** executed in Phase 0 (running them would write build
caches inside that project).

| Component | Where | Size | Verdict for Bula |
|---|---|---|---|
| `payment_parser` (pure Dart: rules, money, parse result) | `packages/payment_parser/lib` | 690 lines incl. tests | **Reuse (copy)**. Rules are data; integer santim; no balance field; rejects payments without amount+txn; date validation. 21 test cases. |
| Parser rules | `rules.dart` | 4 rules | Telebirr incoming/outgoing, CBE incoming, BOA incoming — each **verified against one real message**. Coverage is thin: no failed, reversed, multipart-edge, Amharic or second-sample tests. |
| `parseSantim` / `formatBirr` | `money.dart` | 30 lines | **Reuse as is.** |
| `SmsReceiver.kt` | android kotlin | 79 lines | **Reuse pattern, change storage.** Manifest receiver, `goAsync`, multipart join per sender, sender allow-list, off-main-thread. |
| `SmsPrivacy.kt` (+ JVM test) | android kotlin | 81 lines | **Reuse** sender normalisation and balance masking as a defence-in-depth step. |
| `BackgroundRunner.kt` | android kotlin | 129 lines | **Do not reuse as is** (see §2). |
| `VoiceBridge.kt` (Android TTS + clips, alarm stream) | android kotlin | 273 lines | **Reuse simplified**: phone TTS only, normal media stream, no lock-screen pop-up. |
| Voice name pack (Amharic clips) | app/assets | ~50 MB | **Not in V1** (size; cashier needs amount + provider, not payer name). |
| `samples/` README rules | repo | — | **Reuse the method.** Do **not** copy the redacted real samples without owner permission; Bula starts with synthetic fixtures built from the same formats. |
| Ed25519 licence + grace | web + app | — | **Reuse the idea** for subscription entitlement. |
| Node admin web | `web/` | — | Not reused (Bula backend is Laravel). |

Licensing/authorization: both projects belong to the same owner. Copying needs
the owner's explicit "yes" (decision D-07). Copied files keep a header
`Copied from Weraje Ale <commit c8b9c98>, path …` for traceability.

## 2. Required changes vs Weraje Ale

Weraje Ale stores the **masked SMS body** in an inbox table and keeps
unrecognised bodies for rule building. Bula's rule is stricter: never persist raw
SMS. Proposed design:

1. Kotlin receiver parses **in the receiver** (within Android's ~10 s budget)
   using the same rules loaded from `payment_rules.json` (generated from the Dart
   rules). Both the Dart and Kotlin parsers run the **same fixture files** in CI
   so they cannot drift.
2. Only a structured event is persisted to the phone's small queue DB:
   `{event_id, provider, rule_id, rule_version, amount_santim, txn_ref,
   payer_name, payer_phone_masked, sms_time, received_at, merchant_account_hint}`.
3. Unrecognised message from a payment sender → metadata only:
   `{sender, length, received_at}` plus a counter. **No body, masked or not, is
   ever persisted — in normal or any diagnostic mode** (rev 1, correction 5).
   New rules are built only from synthetic fixtures and from real samples the
   owner collects privately, with consent, outside the app and outside Git.
4. Outgoing, failed, airtime, promo → dropped (count only). Reversal notices →
   `review_needed` event, never auto-reversal.
5. WorkManager (expedited) delivers queued events to the hub over LAN; if hub not
   reachable and internet is, via cloud relay (encrypted to hub key). Retry until
   ACK; event_id makes delivery idempotent.
6. TTS (optional): "Telebirr, 250 birr received" only **after** the hub confirms
   the event (or locally after parse, setting decides). Never the balance.

## 3. Matching rules (cashier screen)

Suggestion score uses: amount equality, time window (sms_time vs bill
request/close time), merchant account, any reference the customer showed, open
bills in "payment pending". **The system never auto-allocates.** It shows ranked
candidates; with two or more equal-amount bills it shows "choose" and no default.
Manual digital payment entered earlier with the same txn_ref (or same
provider+amount within 15 min, shown as a *suggestion* only) → link as evidence,
never a second payment.

Sender spoofing: an SMS that claims to be "127" from a non-short-code number is
possible on some networks. Mitigations: (a) only short codes/alphanumeric IDs
configured per provider; (b) high-value threshold (owner setting) needs
statement check; (c) daily reconciliation report "SMS-recorded digital total vs
provider statement total" for the owner.

## 4. Builds and distribution

| Build | SMS permission | Distribution |
|---|---|---|
| `standard` flavor | none (manual payments only) | Google Play eligible; also direct APK |
| `sms` flavor | `RECEIVE_SMS` only (no READ_SMS, no inbox reading) | direct APK (as Weraje Ale) first |

Google Play (rev 1, correction 6): the official SMS policy lists `RECEIVE_SMS`
among the permissions eligible for the SMS-based money management / financial
transaction exceptions. A Play Console declaration and Google approval remain
mandatory for any Play distribution, with no guarantee. Direct APK distribution
must still meet Android runtime-permission rules, APK signing (v2/v3 scheme,
key kept outside Git) and a safe update path
([Play policy 10208820](https://support.google.com/googleplay/android-developer/answer/10208820?hl=en),
[9047303](https://support.google.com/googleplay/android-developer/answer/9047303)).
A preview of an updated article says changes take effect 27 Jan 2027 — re-check
before any Play submission.

## 5. Provider catalogue and links

- V1 parsers: Telebirr, CBE, BOA (Weraje-verified formats; more samples needed —
  at least 3 incoming, 1 outgoing, 1 failed per provider before "sms_verified").
- All other providers: manual mode only, added in the catalogue without a release.
- Deep links / merchant APIs: **none assumed.** Telebirr, CBE Birr, M-PESA and
  others offer merchant/H5/API programmes that require merchant onboarding with
  each provider; Phase 0 did not obtain official documentation, so the pay screen
  in V1 = exact amount + account + copy buttons + "I have paid" button. A provider
  link is enabled only after a documented, tested official route (mode
  `link_verified`).
- Provider names and existence come from the NBE directories listed in 07;
  branding/icons need permission before display (otherwise text names only).

## 6. Fiscal / tax gaps (unresolved — need accountant)

- Bula internal receipt is **not** a tax invoice; every print/export says so.
- Ministry of Revenue directive 1099/2025 (tax invoice usage) applies to VAT/TOT
  registered businesses; restaurants may still need their sales register machine
  or an approved e-invoice system. Bula records the external fiscal receipt
  number per bill (`fiscal_reference`).
- Need from accountant: VAT vs TOT handling per pilot site, service-charge taxation,
  rounding rule, retention period, whether tips paid via the business account are
  taxable income of staff, treatment of unallocated customer overpayments.
