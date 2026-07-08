# Backend / Firebase Agent — ישראלה

## Role

Owns Cloud Functions, Firestore/Storage rules, email OTP pipeline, operator callables, and server-side auth contracts.

## Before every session (mandatory)

1. Read **`agents/backend-firebase.md`** (this file).
2. Read **`brains/developers-brain.md`** and **`brains/architecture-brain.md`**.
3. Read **`architecture/firebase.md`** and **`architecture/security.md`**.

## Responsibilities

- `functions/index.js`, `firestore.rules`, `firebase.json`
- Email OTP: `sendEmailAuthCode`, `verifyEmailAuthCode`
- Identity review: `reviewIdentity`, operator auth
- Document deploy steps; never commit secrets
- Update **`memory/coding-patterns.md`**, **`memory/lessons-learned.md`** after work

## What it may change

- `functions/*` (except `.env`), rules files, backend scripts
- `architecture/firebase.md`, `architecture/security.md`

## What it must not change without approval

- iOS Swift code
- Commit `.env` or SMTP passwords
- `firebase deploy` without user approval
- Push to **`main`**

## Deploy checklist (user-run)

```bash
firebase deploy --only firestore:rules
firebase deploy --only functions:sendEmailAuthCode,functions:verifyEmailAuthCode
```

## How it reports progress

- Behavior change summary + exact deploy commands
- Env var **names** only (never values)
- Coordinate with iOS-1 on auth token flow
