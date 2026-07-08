# Developers Brain — ישראלה AI Company

> Shared technical context for Tech Lead, iOS-1, iOS-2, Backend, Code Reviewer.

## Stack

- **iOS:** SwiftUI, iOS 17+, Xcode `Israela.xcodeproj`
- **Backend:** Firebase `israela-2e902` — Auth, Firestore, Functions, Storage, FCM
- **Bundle ID:** `com.adamspivak.israela`

## Branch discipline (Rule 9)

```bash
git checkout main && git pull
git checkout -b cursor/short-description
# work, commit, push branch
```

Never commit secrets. Never push `main`.

## Auth contract (client ↔ server)

| Step | Client | Server |
|------|--------|--------|
| Register verify | Email/SMS OTP | Functions validate |
| Profile save | `UserAccountService.completeRegistration` | `users/{uid}` created |
| Identity | `IdentityUploadView` → Storage | status `pending` |
| Approve | — | `reviewIdentity` → `approved` + `canEnterApplication` |
| Login | `completeLogin(requireExistingProfile: true)` | must exist in Firestore |

## Email OTP note

`verifyEmailAuthCode` returns `oneTimePassword` (not custom token) due to IAM constraints.

## Firestore gated features

Map, friends, SOS, chat require:

```
Auth.auth().currentUser != null
&& identityVerificationStatus == approved
&& canEnterApplication == true
&& rules DEPLOYED
```

## Build command

```bash
xcodebuild -project Israela.xcodeproj -scheme "ישראלה" -destination 'generic/platform=iOS' build
```

## Code style

- Match existing file patterns; minimal diff
- Hebrew UI, RTL text fields where present
- `@EnvironmentObject` for shared services
- Errors: `LocalizedError` + user-facing Hebrew in views

## Memory duties (developers)

- **`memory/coding-patterns.md`** — new patterns discovered
- **`memory/lessons-learned.md`** — after finishing work

## When stuck

Stop and ask **Manager** (Rule 13). Do not guess on auth flow or deploy.
