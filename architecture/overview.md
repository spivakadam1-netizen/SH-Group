# Architecture Overview — ישראלה

> High-level system design for agents and developers. App code lives at repo root; Xcode project: `Israela.xcodeproj`.

## Product

**Israela** — iOS app helping Israelis abroad find help in danger (SOS, map, friends, chat). Operator (app owner) approves identity before full access.

| Item | Value |
|------|-------|
| Firebase project | `israela-2e902` |
| Bundle ID | `com.adamspivak.israela` |
| GitHub | `spivakadam1-netizen/SH-Group` |
| Primary branch (latest app work) | `cursor/account-auth-flow` |

---

## Stack

```
┌─────────────────────────────────────────┐
│  iOS App (SwiftUI)                      │
│  Firebase Auth · Firestore · Storage    │
│  Functions · Messaging · Location       │
└─────────────────┬───────────────────────┘
                  │
┌─────────────────▼───────────────────────┐
│  Firebase (israela-2e902)               │
│  · Auth (email OTP, phone SMS)          │
│  · Firestore (users, presence, chat)    │
│  · Cloud Functions (email, review)      │
│  · Storage (identity documents)         │
└─────────────────────────────────────────┘
```

---

## Client modules

| Module | Responsibility |
|--------|----------------|
| `AppRootView` | Top-level routing: auth → profile → identity → permissions → home |
| `UserAccountService` | Session, Firestore profile, identity status, operator flag |
| `EmailAuthService` / `PhoneAuthService` | Send and verify OTP |
| `AppLocationManager` | Location, area, `publicPresence` sync |
| `AppPushNotificationManager` | APNs, FCM token |
| `HomeView` | SOS and main hub |
| `PeopleMapView` | Map of approved users in area |
| `FriendsViews` / `FriendChatView` | Social graph and messaging |
| `AdminApprovalsView` | Operator identity review |

---

## Auth & account flow

### Registration (new user)

```
AuthEntryView → Register
  → full name, nickname, email, phone
  → verify (email 6-digit OTP or SMS)
  → save users/{uid} (canEnterApplication: false)
  → IdentityUploadView (ID or passport photo)
  → pending → operator approves
  → canEnterApplication: true
  → onboarding permissions → Home
```

### Login (returning user)

```
AuthEntryView → Login
  → email + phone
  → verify (email or SMS)
  → server: users/{uid} must exist
  → if approved: skip ID upload → permissions → Home
  → if pending/rejected: identity gate screens
```

### Operator approval

- User uploads document → `identityVerificationStatus: pending`
- Operator uses admin UI or `reviewIdentity` Cloud Function
- On approve: `identityVerificationStatus: approved`, `canEnterApplication: true`

---

## Firestore access model

Server features require **all** of:

1. `Auth.auth().currentUser != null`
2. User document exists in `users/{uid}`
3. `identityVerificationStatus == "approved"`
4. `canEnterApplication == true`
5. **Deployed** `firestore.rules` matching client collections

Collections (typical):

| Collection | Purpose |
|------------|---------|
| `users` | Profile, identity status, approval flags |
| `publicPresence` | Map pins (area-level, approved users) |
| `friendRequests` | Friend graph |
| `chats` / messages | Friend chat |

---

## Cloud Functions (key)

| Function | Purpose |
|----------|---------|
| `sendEmailAuthCode` | Send 6-digit OTP via SMTP |
| `verifyEmailAuthCode` | Validate code, return sign-in credential |
| `reviewIdentity` | Operator approve/reject identity |
| `authenticateOperator` | Operator custom claims |

---

## App entry routing (`AppRootView`)

```
!firebase signed in     → AuthEntryView (login / register)
!hasFirestoreProfile      → RegistrationView (resumeAfterAuth)
!canEnterApplication      → identity gate (upload / wait / rejected)
!onboarding complete      → OnboardingPermissionsFlowView
operator authenticated    → AdminApprovalsView
!location always          → LocationRequiredView
!contacts authorized      → ContactsPermissionView
else                      → HomeView
```

---

## External dependencies

| Dependency | Required for |
|------------|--------------|
| SMTP (Gmail App Password) | Email OTP |
| APNs key in Firebase | Phone SMS on device |
| Firestore rules deploy | Map, friends, chat, SOS writes |
| Operator manual approval | First-time app access |

---

## Documentation map

| File | Audience |
|------|----------|
| `PRODUCT_BRIEF.md` | Product scope and priorities |
| `AGENT_STATUS.md` | Live session coordination |
| `tasks/backlog.md` | Work queue |
| `agents/*.md` | Agent roles and boundaries |
| `architecture/overview.md` | This document |
