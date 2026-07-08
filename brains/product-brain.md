# Product Brain — ישראלה AI Company

> Vision, boundaries, and how we interpret user requests.

## Vision

**Israela** — Israelis abroad helping each other in danger when local authorities may not help. SOS, map presence, friends, chat — behind verified identity and operator approval.

## User is operator

The app owner approves ID/passport uploads before users enter the app. This is a **security and trust** requirement, not optional polish.

## Flow principles (approved)

### Registration (new)
Auth entry → Register → name, email, phone → verify → save profile → ID photo → wait for operator → permissions → app

### Login (returning)
Auth entry → Login → email + phone → verify → server confirms account → if approved, skip ID → app

## Out of scope unless user asks

- New social features
- Changing button layout / navigation for aesthetics
- Removing operator approval
- Dev bypass in production
- Automatic contact with authorities

## Language & UX

- Primary UI: **Hebrew**
- Clear errors (wrong code, no account, pending approval)
- Robot/consent before sending OTP where implemented

## Preference capture

When user states a preference → Product updates **`memory/user-preferences.md`** immediately.

## Conflicts

Product vs engineering → **Manager** → **User** (Rule 14).

## Source docs

- `PRODUCT_BRIEF.md` — detailed backlog alignment
- `memory/user-preferences.md` — living preferences
- `memory/decisions.md` — locked decisions
