# Firebase Architecture — ישראלה

> Backend for `israela-2e902`. **Agents:** see also `AGENTS.md`.

## Services

| Service | Purpose |
|---------|---------|
| Authentication | Phone (WhatsApp OTP via custom token) |
| Firestore | Users, presence, friends, chats, SOS |
| Cloud Functions | OTP, registration, login validation |
| Cloud Messaging | Push (SOS sound: `sos_double_beep.caf`) |
| Hosting | `admin/public` — support, privacy, terms |

Email OTP functions exist (`sendEmailAuthCode`) but **primary auth is WhatsApp only** since 2026-08.

## Collections

### `users/{uid}`

| Field | Notes |
|-------|-------|
| `email`, `phone` | Profile + login lookup |
| `authProvider` | `"phone"` for new registrations |
| `phoneVerified` | `true` after WhatsApp |
| `emailVerified` | `false` (no email OTP) |
| `identityVerificationStatus` | `"approved"` auto on register |
| `canEnterApplication` | `true` after `finalizeRegistration` |

### `publicPresence/{uid}`

Area-level location for map (approved users).

### `phoneAuthCodes/{hash}`

Temporary WhatsApp/SMS OTP storage.

## Key Cloud Functions

| Function | Role |
|----------|------|
| `sendPhoneAuthCode` | Send OTP via WhatsApp (Meta API) |
| `verifyPhoneAuthCode` | Validate code → custom token or link phone |
| `finalizeRegistration` | Create Firestore profile after WhatsApp |
| `verifyLoginCredentials` | Match email+phone to existing user |
| `checkRegistrationAvailability` | Prevent duplicate registration |

## WhatsApp registration flow

```
Client sendPhoneAuthCode(phone, channel: whatsapp)
  → Meta template israela_verification
Client verifyPhoneAuthCode → customToken
Client signIn(customToken)
Client finalizeRegistration(fullName, nickname, email, phone, ...)
  → users/{uid} + publicPresence
```

## Environment (never commit)

`functions/.env.israela-2e902`:

- `WHATSAPP_ACCESS_TOKEN`
- `WHATSAPP_PHONE_NUMBER_ID`
- `SMTP_*` (optional legacy)

## Deploy

```bash
firebase deploy --only functions
firebase deploy --only firestore:rules
firebase deploy --only hosting
```

## Scripts

- `scripts/validate-auth.sh` — client + logic tests
- `scripts/test-registration-logic.js` — mirrors server helpers
