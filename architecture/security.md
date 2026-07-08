# Security Architecture — ישראלה

> Trust model for a safety app with operator-verified identity.

## Threat model (practical)

| Risk | Mitigation |
|------|------------|
| Fake accounts | Email/phone OTP + ID upload + operator approval |
| Unapproved access to map/SOS | Firestore rules + `canEnterApplication` |
| Credential stuffing | OTP expiry; rate limit in Functions |
| Secret leak | Never commit `.env`; rotate SMTP if exposed |
| Privilege escalation | Operator via `authenticateOperator` + custom claims |

## Identity gate

User cannot reach Home until:

1. Firebase Auth session valid
2. `users/{uid}` document exists
3. `identityVerificationStatus == approved`
4. `canEnterApplication == true`

Enforced in **both** client routing (`AppRootView`) and **Firestore rules**.

## Operator role

- Human operator (app owner) reviews ID/passport images
- `reviewIdentity` sets approval flags — not client-writable in production rules
- Admin UI: `AdminApprovalsView` for operator session

## Secrets handling

| Secret | Storage | Never |
|--------|---------|-------|
| SMTP password | Local `functions/.env*` | Git, chat logs in commits |
| Firebase config | `GoogleService-Info.plist` | Public repo if private keys (plist is OK for client SDK) |
| GitHub PAT | User keychain | Committed files |

If SMTP password was shared in chat → **rotate** Gmail App Password.

## Firestore rules principles

- Default deny
- Reads/writes scoped to `request.auth.uid`
- Approved-user checks for social/map collections
- Registration: user can create own doc with `canEnterApplication: false` only

## Client data minimization

- Location: **area-level** precision on map (`locationPrecision: areaOnly`)
- Identity images: Storage with restricted read (operator)

## Git security (process)

- **Rule 8:** No push to `main` by agents
- **Rule 11:** Code review before merge
- Feature branches only for code changes

## Incident response

1. Revoke leaked credentials
2. Document in `memory/bugs-history.md`
3. Manager decision in `memory/decisions.md`
