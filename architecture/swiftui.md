# SwiftUI Architecture — ישראלה

> iOS client structure. Project: `Israela.xcodeproj`, scheme **ישראלה**.

## Pattern

- **Single-activity routing:** `AppRootView` in `AppLocationManager.swift`
- **Shared state:** `@EnvironmentObject` for managers/services
- **Feature views:** mostly stateless + injected dependencies

## Routing state machine

```
isFirebaseSignedIn?
  no  → AuthEntryView (login | register)
  yes → hasFirestoreProfile?
          no  → RegistrationView(resumeAfterAuth)
          yes → canEnterApplication?
                  no  → IdentityUpload | Waiting | Rejected
                  yes → onboarding complete?
                          no  → OnboardingPermissionsFlowView
                          yes → permissions + HomeView
```

Do not bypass this chain from child views.

## Auth UI split

| View | Fields | Next step |
|------|--------|-----------|
| `AuthEntryView` | — | Choose login/register |
| `RegistrationView` | name, nickname, email, phone | Verify → register |
| `LoginView` | email, phone | Verify → login |
| `EmailVerificationView` | 6-digit code | Callback |

## Services

| Service | Type | Role |
|---------|------|------|
| `UserAccountService` | `@EnvironmentObject` | Profile, identity, session |
| `EmailAuthService` | `@ObservedObject` shared | Email OTP |
| `PhoneAuthService` | `@ObservedObject` shared | SMS OTP |
| `AppLocationManager` | `@EnvironmentObject` | Location + presence |
| `AppPushNotificationManager` | `@EnvironmentObject` | Push |

## Key conventions

- Hebrew labels; RTL on text fields: `.environment(\.layoutDirection, .rightToLeft)`
- Brand: `AppBrand.*`, `LogoMarkView`
- Validation: `AuthValidation` before network calls
- Robot consent: `RobotVerificationConsent` before sending codes

## Feature modules (iOS Developer 2)

- `HomeView` — SOS entry
- `PeopleMapView` — map + Firestore presence
- `FriendsViews` / `FriendChatView` — social
- `OnboardingPermissionsFlowView` — notifications, location, contacts

## Build

```bash
xcodebuild -project Israela.xcodeproj -scheme "ישראלה" -destination 'generic/platform=iOS' build
```

## Anti-patterns

- ❌ Second navigation stack that skips auth gates
- ❌ Firestore writes without checking `canEnterApplication`
- ❌ Manual APNs token hacks
- ❌ Dev bypass for production testing of server features
