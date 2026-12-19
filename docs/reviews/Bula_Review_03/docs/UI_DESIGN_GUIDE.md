# Proposed UI reference guide
All PNGs in 02_proposed_UI are newly rendered static concepts, not screenshots of the Bula APK. Use their hierarchy, terminology and workflows, not a requirement for exact pixel matching. The 29 originals in 01_original_screenshots are unchanged.
## Style
Coffee #543427, cream #FAF5ED, gold #E2A83F, warm terracotta #B94C35, green #28785D, blue #356B9E. Readable warm dark ink, neutral borders, no decorative badges. Dark kitchen mode high contrast. Responsive tablet and phone, actual safe areas; minimum touch targets about 48 logical pixels; keyboard/large-font testing. Status labels plus colors. EN/AM native speaker review; do not use literal machine translations without review. Actual photos optional and uploaded by owner; do not ship inaccurate food depictions. Compact text-only quick mode is intentional.
## Screens
01 owner overview — key financial metrics, date range, status/last backup, meaningful chart axis, actionable exceptions.
02 access control — role presets, granular actions, scope and deny by default; stronger auth for changes.
03 backup — local vs off-device state, history, verified recovery/export.
04 staff login — one tap per user then PIN, easy shared tablet switch, no demo PIN exposed.
05 compact waiter POS — assigned session, draft and submitted order separation, quantities, sticky review/send.
06 kitchen — three columns, partial items, timers, return/reject, waiter pickup.
07 cashier — clear due/received/confirmed allocation and tips; references masked; no automatic verification.
08 customer QR — active visit, categories, accessible cart, no download, call waiter, fallback. No food photos in this compact reference; retain optional actual photos in photo mode.
09 devices — hub health, pairing and revocation, offline distinctions.
Figures are fictional examples. For role matching use RBAC doc, for behaviors QA register/workflow docs. Do not hardcode illustrative values.
10 tips — cash held directly versus merchant-held payable, authorized payout and reference.
11 supplies — counts and thresholds, receipts versus supplier payments and expenses.
The standalone HTML companion contains concepts 01–09 in a different responsive HTML layout; PNGs are the authoritative design references. HTML is static and has not been browser-tested in this environment. The PNGs were rendered directly from the design, not captured from a running app. Do not copy illustrative numbers into production.
