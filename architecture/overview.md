# Architecture Overview — ישראלה

> Entry point. **Agents:** read `AGENTS.md` first.

## Product

**Israela** — iOS safety app for Israelis abroad (SOS, map, friends, chat). Auto-approved after WhatsApp registration.

| Item | Value |
|------|-------|
| Firebase | `israela-2e902` |
| Bundle ID | `com.adamspivak.israela` |
| GitHub | `spivakadam1-netizen/SH-Group` |
| App source | `Israela/` directory |
| Xcode scheme | `ישראלה` |

## Stack

```
SwiftUI (Israela/) ──► Firebase Auth / Firestore / Functions / FCM
                              │
                              ▼
                    Security Rules + Cloud Functions
                              │
                              ▼
                    Meta WhatsApp API (OTP)
```

## Module map

| Layer | Components |
|-------|------------|
| Entry | `AppRootView` in `AppLocationManager.swift`, `AuthEntryView` |
| Account | `UserAccountService`, `PhoneAuthService` |
| Features | `HomeView`, `PeopleMapView`, `FriendsViews`, `FriendChatView` |
| Platform | `AppLocationManager`, `AppPushNotificationManager`, contacts |

## Auth (current)

**WhatsApp OTP only** for login and register. Email collected for profile + account lookup.

```
Register: form → WhatsApp OTP → finalizeRegistration → app
Login:    email+phone check → WhatsApp OTP → completeLogin → app
```

See `architecture/firebase.md` and `architecture/swiftui.md`.

## Repo layout

```
Israela/           # iOS app
IsraelaTests/
functions/         # Cloud Functions
admin/public/      # Firebase Hosting
scripts/           # QA & deploy
```

## Documentation index

| File | Content |
|------|---------|
| `AGENTS.md` | Agent handoff (read first) |
| `architecture/firebase.md` | Functions, rules, collections |
| `architecture/swiftui.md` | Views, services, routing |
| `architecture/security.md` | Secrets, approval, rules |
| `FROZEN_FEATURES.md` | Do-not-touch registry |
