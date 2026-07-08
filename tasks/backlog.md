# Backlog — ישראלה

> Manager maintains priority order. Move items to `in-progress.md` when assigned.

Last updated: 2026-07-08

---

## P0 — System blockers

| ID | Task | Owner | Priority |
|----|------|-------|----------|
| P0-1 | Deploy `firestore.rules` | User + Backend | P0 |
| P0-2 | Configure SMTP (`SMTP_PASS` local) | User | P0 |
| P0-3 | Deploy email functions | User + Backend | P0 |
| P0-4 | Firebase Console: Email/Password enabled | User | P0 |
| P0-5 | Push branches to SH-Group | User | P0 |

## P1 — Auth & account

| ID | Task | Owner | Priority |
|----|------|-------|----------|
| P1-4 | E2E email OTP on device | iOS-1 + QA | P1 |
| P1-5 | SMS on physical iPhone | iOS-1 + Backend | P1 |

## P2 — Features (post-approval)

| ID | Task | Owner | Priority |
|----|------|-------|----------|
| P2-6 | Re-verify map/friends/SOS after rules deploy | iOS-2 + QA | P2 |

## P3 — Release & process

| ID | Task | Owner | Priority |
|----|------|-------|----------|
| P3-1 | Full regression `cursor/account-auth-flow` | QA | P3 |
| P3-2 | Merge auth branch after QA + review | Manager | P3 |
| P3-3 | TestFlight build | iOS-2 | P3 |
| DOC-3 | Seed first QA/code review reports | QA + Reviewer | P3 |

---

## How to use

1. Manager picks top item → moves row to **`tasks/in-progress.md`**
2. Blocked → **`tasks/blocked.md`**
3. Done → **`tasks/done.md`**
