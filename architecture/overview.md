# Architecture Overview — ישראלה

> Entry point. See also `architecture-brain.md` and deep-dive docs.

## Product

**Israela** — iOS safety app for Israelis abroad (SOS, map, friends, chat). Operator-approved identity required.

| Item | Value |
|------|-------|
| Firebase | `israela-2e902` |
| Bundle ID | `com.adamspivak.israela` |
| GitHub | `spivakadam1-netizen/SH-Group` |
| Latest app branch | `cursor/account-auth-flow` |

## Stack diagram

```
SwiftUI App ──► Firebase Auth / Firestore / Functions / Storage / FCM
                      │
                      ▼
              Security Rules + Cloud Functions
```

## Module map

| Layer | Components |
|-------|------------|
| Entry | `AppRootView`, `AuthEntryView` |
| Account | `UserAccountService`, auth services |
| Features | `HomeView`, map, friends, chat |
| Platform | Location, push, contacts |

## Auth flows

See **`architecture/firebase.md`** (server) and **`architecture/swiftui.md`** (client).

**Register:** verify → profile → ID → pending → approve → app  
**Login:** verify → existing user → approved → app (no ID)

## Documentation index

| File | Content |
|------|---------|
| `architecture/firebase.md` | Functions, rules, collections |
| `architecture/swiftui.md` | Views, services, routing |
| `architecture/security.md` | Secrets, approval, rules model |

## AI company workflow

```
Manager → assign → cursor/* branch → QA → Code Review → user merge → main
```

Never push directly to `main`.
