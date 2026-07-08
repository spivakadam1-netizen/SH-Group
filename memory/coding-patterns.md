# Coding Patterns — ישראלה

> Developers update when discovering better patterns. Prefer these over inventing new ones.

---

## SwiftUI / iOS

### App routing
- Centralize flow in `AppRootView` (`AppLocationManager.swift`); views should not navigate around gates.

### Services
- Singleton shared services: `UserAccountService.shared`, auth services as `@ObservedObject` or shared.
- `@EnvironmentObject` for `AppLocationManager`, `UserAccountService`, push/contacts managers.

### Auth forms
- Trim and normalize email: `.lowercased()`, phone validation via `AuthValidation`.
- Separate `LoginView` (email+phone only) vs `RegistrationView` (full profile).

### Async auth completion
```swift
Task { @MainActor in
    try await accountService.completeLogin(...)
}
```

### Errors
- Use `LocalizedError` in services; show Hebrew `errorDescription` in views.

---

## Firebase client

### Profile gate
```swift
var canEnterApplication: Bool {
    identityStatus == .approved && (currentProfile?.canEnterApplication ?? false)
}
```

### Login must require existing profile
- `finalizeAuthenticationAfterVerify(..., requireExistingProfile: true)` for login path only.

### Firestore listener
- Start `startListeningToCurrentUser()` only when Firebase signed in **and** profile exists.

---

## Backend

### Email OTP
- Store hashed/expiring codes in Firestore or memory; return `oneTimePassword` for client sign-in.

### Never commit
- `functions/.env*`, SMTP passwords, service account JSON.

---

## Git

- Branch: `cursor/<description>`
- Commit: concise message, why not what
- One concern per branch when possible

---

## Template for new patterns

```markdown
### <pattern name>
- Context:
- Pattern:
- Example file:
- Added by: agent, date
```
