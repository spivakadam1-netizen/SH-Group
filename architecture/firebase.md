# Firebase Architecture — ישראלה

> Backend design for `israela-2e902`.

## Services used

| Service | Purpose |
|---------|---------|
| Authentication | Email/password OTP, phone SMS |
| Firestore | Users, presence, friends, chats |
| Cloud Functions | OTP, identity review, operator |
| Storage | Identity document images |
| Cloud Messaging | Push notifications |

## Collections

### `users/{uid}`

Key fields:

| Field | Type | Notes |
|-------|------|-------|
| `email`, `phone` | string | Login identifiers |
| `fullName`, `nickname` | string | Profile |
| `identityVerificationStatus` | string | `notSubmitted` · `pending` · `approved` · `rejected` |
| `canEnterApplication` | bool | `true` only after operator approve |
| `authProvider` | string | `email` or `phone` |

### `publicPresence/{uid}`

- Written by approved users only (client + rules)
- Area-level coordinates for map privacy

### `friendRequests`, `chats`

- Require authenticated approved user per rules

## Cloud Functions

| Function | Trigger | Role |
|----------|---------|------|
| `sendEmailAuthCode` | HTTPS callable | SMTP 6-digit OTP |
| `verifyEmailAuthCode` | HTTPS callable | Validate + return sign-in credential |
| `reviewIdentity` | HTTPS callable | Operator approve/reject |
| `authenticateOperator` | HTTPS callable | Set operator claim |

## Email OTP flow

```
Client sendEmailAuthCode(email)
  → Function stores code, sends SMTP
Client verifyEmailAuthCode(email, code)
  → Returns oneTimePassword for Firebase Auth sign-in
Client finalizeAuthenticationAfterVerify / completeRegistration
```

## Identity review flow

```
Client uploads to Storage → updates user pending
Operator reviewIdentity(userId, approved)
  → approved + canEnterApplication: true
Client listener updates → AppRootView allows home
```

## Rules deployment

**Critical:** Client code assumes rules in repo; production needs:

```bash
firebase deploy --only firestore:rules
```

Without deploy: permission-denied on map, friends, SOS, chat.

## Environment (local, never commit)

- `functions/.env.israela-2e902` — `SMTP_PASS`, etc.

## Scripts

- `scripts/approve-user.js` — CLI operator approve (if used)
