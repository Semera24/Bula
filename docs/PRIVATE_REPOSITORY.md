# Making the Bula repository private (prepared, not done)

The repository `github.com/Semera24/Bula` is **public**. The owner decides
when to change it; this page lists what to check before and after.

## Already checked (21 Dec 2026)

- **No secrets in any commit.** Full history scanned for private keys,
  API keys and tokens (Google, GitHub, Slack, AWS, Stripe, Chapa), JWTs, and
  for committed key, env and database files. Nothing was found.
  - The only env file is `deploy/.env.example`, whose password fields are
    empty.
  - The local PostgreSQL file `.env.postgres-dev` and the spike's
    certificates are git-ignored and were never committed.
- **One file depends on the public URL:** `docs/DEPLOY.md` step 3 clones
  the repository on the server. Phase 3 replaces this with uploading a built
  image, so the server never needs the source or GitHub access.
- No GitHub Actions, Pages or badges depend on visibility.

## What "private" does and does not do

- **It stops new readers.** It does **not** recall copies already made: the
  repository has been public since 20 Dec 2026, so anyone could have cloned
  or forked it. No secret was ever in it, so no key needs changing because
  of that.
- The commit author name and email (Yonas Sayfu,
  guanguttechplus@gmail.com) stay in the history; they are published on
  purpose in the app's About page.

## Steps (owner, when ready)

1. GitHub → Bula → Settings → General → Danger zone → **Change visibility →
   Private**.
2. On the Mac and the laptop, clone and pull work as before once signed in
   (`gh auth login`, or a personal access token limited to this repository).
3. Anyone else who needs access (a reviewer): add them as a collaborator
   with read access only.
4. Weraje Ale's repository (`Semera24/WerajeAle`): check its visibility the
   same way. This laptop could not reach GitHub to check it.
