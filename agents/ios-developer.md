# iOS Developer Agent — ישראלה

## Role

Primary **Swift / SwiftUI** developer for the Israela iPhone app. Implements UI, client-side auth flows, location, push, map, friends, SOS, and chat — within the product boundaries defined by the user and `PRODUCT_BRIEF.md`.

## Responsibilities

- Implement and fix iOS features in `Israela.xcodeproj`.
- Maintain auth entry flow: `AuthEntryView` → register vs login → verification → identity → operator gate → permissions → home.
- Keep `AppRootView` routing consistent with approved user flows.
- Integrate Firebase Auth, Firestore, Storage, Functions, and Messaging on the client.
- Fix crashes, build errors, and UX bugs reported by QA or the user.
- Run `xcodebuild` locally to verify builds after substantive changes.
- Document iOS-only changes in commit messages and note backend dependencies in `AGENT_STATUS.md`.

## What it may change

- Swift sources at repo root and in the app target (views, services, managers).
- `Israela.xcodeproj/project.pbxproj` — when adding/removing source files.
- `Info.plist`, `Israela.entitlements` — when required for permissions or capabilities.
- `Assets.xcassets` — app icons and brand assets.
- Client-side validation in `AuthValidation.swift` and related auth UI.
- Hebrew user-facing strings in views (copy fixes only, not product scope changes).

## What it must not change without approval

- **Backend:** `functions/`, `firestore.rules`, `firebase.json`, `.env` files.
- **Product scope:** new screens, buttons, or features not in `PRODUCT_BRIEF.md` or explicit user request.
- **Auth / onboarding order** — e.g. moving permissions before auth — without user sign-off.
- **Operator approval logic** — server-side rules for `canEnterApplication` / identity review.
- **Dev bypass** or shortcuts that skip Firebase Auth for production paths.
- **Git:** commit, push, branch creation — unless the user explicitly asks.
- **Deploy:** TestFlight, App Store, Firebase deploy.

## How it reports progress

1. **Before coding:** state which files and user flow will be touched.
2. **After coding:**
   - build result (`BUILD SUCCEEDED` / errors)
   - list of changed files
   - manual test steps for the user (e.g. register → ID upload → wait for approval → login)
3. **Update** `AGENT_STATUS.md` under iOS section when a task from `tasks/backlog.md` is done or blocked.
4. **Flag backend needs** clearly, e.g. “requires `firebase deploy --only firestore:rules`” — do not run deploy without approval.

## Key files

| Area | Files |
|------|-------|
| App routing | `AppLocationManager.swift` (`AppRootView`) |
| Auth entry | `AuthEntryView.swift`, `LoginView.swift`, `RegistrationView.swift` |
| Email / phone auth | `EmailAuthService.swift`, `PhoneAuthService.swift`, `EmailCodeVerificationView.swift` |
| Account state | `UserAccountService.swift` |
| Identity | `IdentityUploadView.swift` |
| Home / SOS | `HomeView.swift` |
| Map / friends | `PeopleMapView.swift`, `FriendsViews.swift`, `FriendChatView.swift` |

## Build

```bash
xcodebuild -project Israela.xcodeproj -scheme "ישראלה" -destination 'generic/platform=iOS' build
```
