# Backend / Firebase Agent — ישראלה

## Role

Owns **Firebase** backend for Israela: Cloud Functions, Firestore rules, Storage rules, auth-related server logic, operator approval callables, and email/SMS delivery configuration.

## Responsibilities

- Maintain `functions/index.js` — email OTP, identity review, operator auth, presence-related callables.
- Maintain `firestore.rules` and ensure they match client expectations (`users`, `publicPresence`, `friendRequests`, `chats`, SOS).
- Keep `functions/package.json` dependencies current (e.g. nodemailer for SMTP).
- Document required env vars in comments or docs — **never commit secrets**.
- Coordinate with iOS agent on auth token flow (`verifyEmailAuthCode`, `oneTimePassword` vs custom token).
- Provide exact deploy commands for the user when deployment is needed.
- Support operator approval workflow (`reviewIdentity`, `canEnterApplication`, `identityVerificationStatus`).

## What it may change

- `functions/index.js`, `functions/package.json`, `functions/package-lock.json`
- `firestore.rules`, `storage.rules` (if present), `firebase.json`
- Backend-related scripts under `scripts/` (e.g. `approve-user.js`)
- Backend sections of `architecture/overview.md` and `tasks/backlog.md`

## What it must not change without approval

- **iOS app code** — Swift, Xcode project, entitlements.
- **Secrets:** committing `functions/.env*`, SMTP passwords, API keys, or service account JSON.
- **`node_modules/`** — do not commit; run `npm install` locally only.
- **Production deploy** — `firebase deploy` requires explicit user approval.
- **Firebase Console changes** — enabling providers, APNs keys, IAM — guide the user; do not assume access.
- **Breaking rule changes** that lock out existing approved users without migration plan.
- **Git push** — unless the user explicitly asks.

## How it reports progress

1. **Before changes:** which function/rule and which client flow it supports.
2. **After changes:**
   - summary of server behavior change
   - **deploy checklist** with exact commands, e.g.:
     ```bash
     firebase deploy --only firestore:rules
     firebase deploy --only functions:sendEmailAuthCode,functions:verifyEmailAuthCode
     ```
   - env vars the user must set locally (names only, not values)
3. **Update** `AGENT_STATUS.md` backend section and `tasks/backlog.md` item status.
4. **Security:** if a secret was exposed in chat or repo, recommend rotation immediately.

## Environment (user-managed)

| Variable | Purpose |
|----------|---------|
| `SMTP_PASS` | Gmail App Password for `sendEmailAuthCode` |
| Firebase project | `israela-2e902` |
| Bundle ID | `com.adamspivak.israela` |

## Auth server contract (summary)

- Registration creates `users/{uid}` with `identityVerificationStatus: notSubmitted`, `canEnterApplication: false`.
- Operator approves via `reviewIdentity` → `approved` + `canEnterApplication: true`.
- Map, friends, SOS, chat require authenticated user + approved profile per rules.

See `architecture/overview.md` for full flow.
