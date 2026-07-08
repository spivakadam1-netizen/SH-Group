# Lessons Learned — ישראלה

> All agents append after finishing significant work. Newest first.

---

## 2026-07-08 — Auth & server coupling

- Map/friends/SOS failures are often **missing Firebase Auth + undeployed rules**, not random UI bugs.
- Dev bypass removed — all server features need real auth session.
- Users need a **new OTP code** per login attempt; reused codes cause confusing loops.

## 2026-07-08 — Email verification

- `verifyEmailAuthCode` must return credential the client can consume (`oneTimePassword`).
- SMTP must be configured locally; empty `SMTP_PASS` fails silently from user perspective.

## 2026-07-08 — Git / GitHub

- Cursor sandbox cannot push without user Terminal auth (PAT or SSH).
- Branch `cursor/account-auth-flow` holds latest auth work ahead of `main`.

## 2026-07-08 — Process

- Documentation-only branches (`agents-workspace`) should not mix with app code commits.
- Split iOS: auth (dev-1) vs features (dev-2) reduces merge conflicts.

## Template (copy for new entries)

```markdown
## YYYY-MM-DD — <topic>
- What happened:
- Root cause:
- Fix / outcome:
- Agent:
```
