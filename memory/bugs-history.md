# Bugs History — ישראלה

> QA updates after finding bugs. Track status until verified fixed.

Format: `ID | Date | Severity | Branch | Status | Summary`

---

| ID | Date | Sev | Branch | Status | Summary | Owner |
|----|------|-----|--------|--------|---------|-------|
| BUG-001 | 2026-07-07 | P1 | main | Fixed (local) | Email verify loop after correct code | ios-1 |
| BUG-002 | 2026-07-07 | P0 | main | Blocked | Map/friends/SOS fail without auth+rules | env |
| BUG-003 | 2026-07-07 | P1 | main | Blocked | Email OTP not sent — SMTP empty | user |
| BUG-004 | 2026-07-07 | P2 | main | Open | SMS auth fails on device (APNs/reCAPTCHA) | ios-1/backend |

---

## Status keys

- **Open** — reproduced, not fixed
- **In progress** — developer branch active
- **Fixed** — merged or on feature branch awaiting QA
- **Blocked** — needs user/env action
- **Won't fix** — product decision

## Template

```markdown
### BUG-XXX — <title>
- Found: YYYY-MM-DD by QA
- Branch: cursor/...
- Steps to reproduce:
- Expected / Actual:
- Fix commit:
- Verified: YYYY-MM-DD
```
