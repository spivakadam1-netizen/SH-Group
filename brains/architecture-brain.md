# Architecture Brain — ישראלה AI Company

> System design mental model for all technical agents.

## Layers

```
┌──────────────────────────────────────┐
│ Presentation (SwiftUI Views)       │
├──────────────────────────────────────┤
│ Services (UserAccount, Email, etc.)  │
├──────────────────────────────────────┤
│ Firebase SDK (Auth, Firestore, ...)  │
├──────────────────────────────────────┤
│ Cloud Functions + Security Rules     │
└──────────────────────────────────────┘
```

## App entry router (`AppRootView`)

Single source of truth for which screen shows:

1. Firebase signed out → auth entry
2. No Firestore profile → resume registration
3. Not approved → identity gate
4. Onboarding incomplete → permissions
5. Operator mode → admin
6. Location/contacts → permission screens
7. Else → `HomeView`

**Do not** duplicate this logic in individual views.

## Data ownership

| Data | Owner writer | Readers |
|------|--------------|---------|
| `users/{uid}` | Client on register; Functions on review | Client, rules |
| `publicPresence` | `AppLocationManager` | Map (approved users) |
| Identity images | Storage upload from client | Operator admin |
| Chat messages | Client | Friends with rules |

## Cross-cutting concerns

- **Location:** area-level precision for privacy (`locationPrecision: areaOnly`)
- **Push:** APNs via Firebase Messaging; no manual `setAPNSToken` hacks
- **Errors:** `FirestoreErrorMessages` for permission denied UX

## Deep dives

| Doc | Topic |
|-----|-------|
| `architecture/overview.md` | End-to-end |
| `architecture/firebase.md` | Backend detail |
| `architecture/swiftui.md` | iOS patterns |
| `architecture/security.md` | Auth, secrets, rules |

## Change protocol

Architecture change → Tech Lead doc update → Manager decision in `memory/decisions.md`.
