# Backlog — ישראלה

> Prioritized work queue. Manager maintains order; agents update status on their items.
> **Status keys:** `Todo` · `In progress` · `Done` · `Blocked`

Last updated: 2026-07-08

---

## P0 — System blockers (user + backend)

| ID | Task | Owner | Status | Notes |
|----|------|-------|--------|-------|
| P0-1 | Deploy `firestore.rules` to `israela-2e902` | User + Backend | Blocked | `firebase deploy --only firestore:rules` |
| P0-2 | Configure SMTP in `functions/.env.israela-2e902` | User | Blocked | `SMTP_PASS` — never commit |
| P0-3 | Deploy email functions after SMTP | User + Backend | Blocked | `sendEmailAuthCode`, `verifyEmailAuthCode` |
| P0-4 | Firebase Console: enable Email/Password auth | User | Todo | Required for email OTP sign-in |
| P0-5 | Push `cursor/account-auth-flow` → merge to `main` on SH-Group | User | Todo | Auth required in Terminal |

---

## P1 — Account & auth (iOS)

| ID | Task | Owner | Status | Notes |
|----|------|-------|--------|-------|
| P1-1 | Auth entry: separate register vs login | iOS | Done | `AuthEntryView`, branch `cursor/account-auth-flow` |
| P1-2 | Register: profile → ID → operator approval | iOS | Done | `AppRootView` gate order |
| P1-3 | Login: email + phone verify, skip ID if approved | iOS | Done | `completeLogin` + `requireExistingProfile` |
| P1-4 | End-to-end email OTP on device | iOS + QA | Blocked | Depends on P0-2, P0-3 |
| P1-5 | SMS auth on physical iPhone | iOS + Backend | Blocked | APNs / reCAPTCHA in Firebase |

---

## P2 — Core features (requires approved auth)

| ID | Task | Owner | Status | Notes |
|----|------|-------|--------|-------|
| P2-1 | Map / `publicPresence` for approved users | iOS | Done | Needs P0-1 |
| P2-2 | Friends + friend requests | iOS | Done | Needs P0-1 |
| P2-3 | SOS flow with location refresh | iOS | Done | Test on device |
| P2-4 | Friend chat | iOS | Done | Needs P0-1 |
| P2-5 | Operator admin approvals UI | iOS | Done | `/admin` path |

---

## P3 — QA & release

| ID | Task | Owner | Status | Notes |
|----|------|-------|--------|-------|
| P3-1 | Full regression on `cursor/account-auth-flow` | QA | Todo | See `agents/qa.md` checklist |
| P3-2 | Merge auth branch to `main` after QA pass | Manager | Todo | User approval |
| P3-3 | TestFlight build | iOS | Todo | After merge |

---

## Agent workspace (docs)

| ID | Task | Owner | Status | Notes |
|----|------|-------|--------|-------|
| DOC-1 | Agents workspace documentation | Manager | Done | Branch `agents-workspace` |
| DOC-2 | Keep `AGENT_STATUS.md` in sync after each session | All | In progress | |

---

## Suggested next action

1. User: authenticate GitHub and push `cursor/account-auth-flow`.
2. User: deploy Firestore rules + configure SMTP.
3. QA: run registration → approval → login regression.
4. Manager: merge to `main` when green.
