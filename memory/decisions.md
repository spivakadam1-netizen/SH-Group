# Decisions Log — ישראלה

> Manager updates this after every important decision. Immutable history — append only.

Format: `YYYY-MM-DD | Decision | Rationale | Owner`

---

## 2026-07-08 — AI company workspace

| Decision | Rationale | Owner |
|----------|-----------|-------|
| Adopt Claude Code + Cursor multi-agent workflow | Scale development with clear roles and merge gates | Manager |
| No direct push to `main` | Protect production branch | Manager |
| QA + Code Review required before merge | Quality and security for safety app | Manager |

## 2026-07-08 — Account auth flow

| Decision | Rationale | Owner |
|----------|-----------|-------|
| Separate registration vs login at `AuthEntryView` | User requirement — do not mix flows | Product / User |
| Login skips ID upload for approved users | Returning users should not re-upload documents | Product / User |
| Profile saved only after verification | Prevent orphan accounts | Tech Lead |
| Operator must approve before `canEnterApplication` | Trust and safety | Product / User |
| Email OTP via `oneTimePassword` not custom token | Firebase IAM `signBlob` limitation | Backend |

## 2026-07-08 — Repository

| Decision | Rationale | Owner |
|----------|-----------|-------|
| GitHub remote: `spivakadam1-netizen/SH-Group` | User designated repo | User |
| Latest app work on `cursor/account-auth-flow` | Auth flow implementation branch | Tech Lead |

## 2026-07-08 — Feature Freeze policy

| Decision | Rationale | Owner |
|----------|-----------|-------|
| Frozen registry in `FROZEN_FEATURES.md` | Protect completed work from unnecessary AI edits | Founder |
| Only critical / security / compatibility fixes on Frozen scope | Balance stability vs safety | Founder |
| 4-step approval before any Frozen change | Explicit Founder control | Founder |

## 2026-07-08 — Coding task workflow

| Decision | Rationale | Owner |
|----------|-----------|-------|
| Mandatory 10-step workflow for all coding tasks | Plan, verify build/tests, honest reporting | Founder |
| Documented in `DEVELOPMENT_WORKFLOW.md` + `.cursor/rules/coding-workflow.mdc` | Persistent agent compliance | Manager |

## Pending decisions (need user)

| Topic | Question |
|-------|----------|
| Merge to `main` | When QA + review pass, user approves merge |
| SMS vs email primary | Email preferred until APNs fixed |
