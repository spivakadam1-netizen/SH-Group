# Frozen Features Registry — ישראלה

> **Company policy (2026-07-08):** When the Founder marks a feature, screen, or flow as **"finished"** or **"ready"**, it becomes **Frozen**.

## What Frozen means

No AI agent may modify a Frozen item except for:

- **Critical bug fixes** — app broken, data loss, crash in production path
- **Security fixes** — vulnerability, credential leak, auth bypass
- **Compatibility fixes** — Xcode/iOS/Firebase SDK breakage blocking build or deploy

**Forbidden without explicit unfreeze approval:**

- Refactoring, cleanup, renaming files
- UI changes (layout, copy, styling)
- Logic changes (behavior, routing, validation rules)
- "While we're here" improvements

## Before changing a Frozen feature

Any agent **must** stop and present:

1. **Why** the change is necessary (which allowed category)
2. **Every affected file** (full paths)
3. **Risk estimate** (Low / Medium / High + what could break)
4. **Wait for Founder approval** — do not implement until approved

## How to freeze

Founder says: *"[Name] is finished"* or *"[Name] is ready"*.

An agent then adds a row to the registry below with date, scope, files, and branch.

## How to unfreeze

Founder explicitly says: *"Unfreeze [Name]"* with reason. Log the unfreeze in **Change log** at bottom.

---

## Registry

| ID | Feature / flow | Frozen on | Branch | Scope (files) | Notes |
|----|----------------|-----------|--------|---------------|-------|
| FZ-001 | Auth entry — בחירה הרשמה/התחברות | 2026-07-08 | qa-automation-phase-1 | `AuthEntryView.swift` | Founder marked «מוכן» |

---

## Quick reference — likely candidates (NOT frozen until marked)

These are **not** Frozen until the Founder explicitly says so:

| Area | Key files |
|------|-----------|
| Auth entry (login/register choice) | `AuthEntryView.swift` — **Frozen FZ-001** |
| Registration flow | `RegistrationView.swift`, `PhoneVerificationView.swift`, `EmailCodeVerificationView.swift` |
| Login flow | `LoginView.swift` |
| App routing / gates | `IsraelaApp.swift` (AppRootView), `UserAccountService.swift` |
| Identity upload | `IdentityUploadView.swift` |
| Auth validation helpers | `AuthValidation.swift` |
| QA Phase 1 automation | `IsraelaTests/`, `scripts/validate-auth.sh`, `.github/workflows/ios-ci.yml` |

---

## Change log

| Date | Action | Feature ID | By | Reason |
|------|--------|------------|-----|--------|
| 2026-07-08 | Frozen | FZ-001 | Founder | Auth entry screen marked ready |
