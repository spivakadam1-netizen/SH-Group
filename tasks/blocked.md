# Blocked — ישראלה

> Tasks waiting on user, environment, or external dependency.

Last updated: 2026-07-08

| ID | Task | Blocker | Owner | Action required |
|----|------|---------|-------|-----------------|
| P0-1 | Deploy firestore.rules | Rules not on server | User | `firebase deploy --only firestore:rules` |
| P0-2 | SMTP for email OTP | `SMTP_PASS` empty | User | Set in `functions/.env.israela-2e902` (local only) |
| P0-3 | Deploy email functions | Depends P0-2 | User | Deploy after SMTP |
| P0-4 | Email/Password provider | Console config | User | Firebase Console → Authentication |
| P0-5 | GitHub push | No credentials in Cursor | User | PAT or SSH in Terminal |
| P1-4 | E2E email OTP | P0-2, P0-3 | QA | Unblock P0 first |
| P1-5 | SMS on device | APNs / reCAPTCHA | User + Backend | Firebase APNs key |
| P3-1 | Full regression | P0 + approval flow | QA | Deploy + test account |

---

## Unblock protocol

1. Manager notifies user with **exact command or URL**
2. User confirms done
3. Manager moves task to `in-progress.md` or `backlog.md`
