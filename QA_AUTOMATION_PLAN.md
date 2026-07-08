# QA & Automation Plan — Israela

> **Author:** Senior iOS + QA + Automation Agent  
> **Date:** 2026-07-08  
> **Branch scanned:** `ai-company-brains` (workspace) · app truth on `cursor/account-auth-flow`  
> **Status:** Analysis only — **no app code changed** · awaiting Founder approval before fixes

---

## 1. Current app status

### What exists

| Area | Status | Evidence |
|------|--------|----------|
| **iOS app** | Builds (last verified on `cursor/account-auth-flow`) | `Israela.xcodeproj`, `xcodebuild` history |
| **Auth entry** | Implemented on feature branch | `AuthEntryView`, login/register split |
| **Email OTP** | Code + Cloud Functions exist | `EmailAuthService`, `functions/index.js` |
| **Phone SMS** | Implemented, fragile on device | `PhoneAuthService`, BUG-004 |
| **Identity upload** | Implemented | `IdentityUploadView`, Storage |
| **Operator admin** | Web `/admin` + in-app views | `AdminApprovalsView`, `ADMIN_PORTAL.md` |
| **SOS** | Implemented client-side | `HomeView`, `sosAlerts` rules |
| **Map / friends / chat** | Implemented client-side | `PeopleMapView`, `FriendsViews`, `FriendChatView` |
| **Firestore rules** | In repo, **deploy status unknown** | `firestore.rules`, tasks/blocked P0-1 |
| **Unit / UI tests** | **None** | No test target in `project.pbxproj` |
| **CI** | **None** | No GitHub Actions |
| **Automation** | Minimal | `scripts/validate-auth.sh` only |

### Branch reality (critical)

| Branch | Contents |
|--------|----------|
| `main` | Older app — **missing** auth-flow work |
| `cursor/account-auth-flow` | Latest app: auth gates, email OTP, identity flow |
| `ai-company-brains` | Company docs only — **not** the app release branch |

**Risk:** Testing or shipping from the wrong branch gives false conclusions.

### Environment blockers (not code bugs — still break the app)

| ID | Blocker | Symptom |
|----|---------|---------|
| P0-1 | Firestore rules not deployed | Map, friends, SOS, chat → permission denied |
| P0-2 | SMTP not configured | Email 6-digit OTP never arrives |
| P0-3 | Email functions deploy after SMTP | Callable errors |
| P0-4 | Email/Password provider in Console | Sign-in after verify fails |
| P0-5 | Operator approval required | Stuck on waiting screen (by design) |

---

## 2. Biggest risks (ranked)

### P0 — Safety & trust

| # | Risk | Why it matters | Can break |
|---|------|----------------|-----------|
| R1 | **SOS without live Firebase + rules + approval** | Life-safety feature | Silent fail, false confidence |
| R2 | **Production config lag** (rules/SMTP undeployed) | Looks like “app broken” | All server features |
| R3 | **DEBUG simulator auto-approve identity** | QA false PASS | `IdentityUploadView.onAppear` → `approveSimulatorDemoIdentityIfNeeded()` |
| R4 | **DEBUG operator offline sign-in** | Bypasses real operator auth | `signInOperatorOffline` in `UserAccountService` |

### P1 — Auth & account

| # | Risk | Why |
|---|------|-----|
| R5 | **Dual email paths** (6-digit vs sign-in link fallback) | Different UX; hard to test one path |
| R6 | **Login creates Firebase user without Firestore profile** | Edge case: register vs login confusion |
| R7 | **Email/phone mismatch after verify** | `emailMismatch` / `phoneMismatch` throws |
| R8 | **Auth state vs UI bootstrap race** | `AppRootView` bootstrap + `startAuthStateListener` timing |
| R9 | **`isOperator()` always returns `false`** | Dead operator local sign-in path |

### P2 — Architecture & maintainability

| # | Risk | Why |
|---|------|-----|
| R10 | **No automated tests** | Every change is manual regression |
| R11 | **Flat Swift layout** (30+ files at repo root) | Hard for agents/humans to navigate |
| R12 | **Documentation drift** | `PRODUCT_BRIEF.md` stale vs `cursor/account-auth-flow` |
| R13 | **UserDefaults + Firestore dual state** | Stale locks, `registrationPendingApproval` |
| R14 | **`identityGateView` `.approved` fallback** | Shows waiting screen if approved but `canEnterApplication` false |

### P3 — Platform

| # | Risk | Why |
|---|------|-----|
| R15 | **SMS / APNs / reCAPTCHA on device** | BUG-004 open |
| R16 | **Always location required** | SOS/map degraded if user revokes |
| R17 | **No Crashlytics / structured logging** | Production failures invisible |

---

## 3. Bugs found

### Confirmed / documented

| ID | Sev | Status | Summary | Branch |
|----|-----|--------|---------|--------|
| BUG-001 | P1 | Fixed (local, unverified on device) | Email verify loop after correct code | `cursor/account-auth-flow` |
| BUG-002 | P0 | **Blocked (env)** | Map/friends/SOS fail without auth + deployed rules | env |
| BUG-003 | P1 | **Blocked (env)** | Email OTP not sent — SMTP empty | env |
| BUG-004 | P2 | **Open** | SMS auth fails on physical iPhone | device |

### New findings (this scan)

| ID | Sev | Status | Summary | File / area |
|----|-----|--------|---------|-------------|
| BUG-005 | P1 | Open | Simulator DEBUG auto-approves identity locally — **not** server truth | `IdentityUploadView`, `UserAccountService.approveSimulatorDemoIdentityIfNeeded` |
| BUG-006 | P2 | Open | DEBUG operator offline login bypasses Firebase claims | `UserAccountService.signInOperatorOffline` |
| BUG-007 | P2 | Open | `isOperator()` hardcoded `false` — operator local sign-in unreachable | `UserAccountService` L610 |
| BUG-008 | P2 | Open | `main` branch missing latest auth flow — easy to test wrong code | git |
| BUG-009 | P3 | Open | `identityGateView` case `.approved` shows waiting UI (edge inconsistency) | `AppLocationManager` |
| BUG-010 | P3 | Open | No test target — zero regression safety net | `Israela.xcodeproj` |

**Note:** BUG-005/006 may be intentional for dev — must be **excluded from QA PASS** on simulator or gated behind explicit dev flag with banner.

---

## 4. What can break (failure modes)

### Auth flow

```
Register → OTP fail (SMTP) → fallback email link → different verify UI
Login → verify OK → no Firestore doc → accountNotFound → signOut
Login → verify OK → profile pending → stuck waiting (expected)
Verify OK → email on Firebase ≠ form email → emailMismatch
```

### After approval

```
Rules not deployed → permission denied on map/SOS/friends/chat
Location not Always → LocationRequiredView blocks home
Contacts denied → ContactsPermissionView blocks home
No push token → SOS push may not reach others
```

### SOS specific

```
No coordinate within timeout → SOS send fails or weak location
sosAlerts create requires isApprovedUser() in rules
Listener restart on locationGroupKey change → missed alerts if race
```

### Data integrity

```
UserDefaults isRegistered / currentUserId stale after signOut edge cases
completeRegistration: existing doc → signOut + accountAlreadyExists
Firestore listener stopped when auth drops → UI desync
```

---

## 5. Tests needed

### Priority 0 — Unit tests (Swift Testing or XCTest)

| Suite | Cases |
|-------|-------|
| `AuthValidationTests` | Israeli phone, email edge cases (match `scripts/validate-auth.sh`) |
| `UserAccountServiceTests` | `normalizedEmail`, `normalizedPhone`, `canEnterApplication`, `requireExistingProfile` login path (mock Firestore) |
| `IdentityVerificationStatusTests` | Raw value parsing, Hebrew titles |
| `OnboardingGateTests` | `isLiveComplete` logic with mock managers |

### Priority 1 — Integration / UI tests

| Flow | Device |
|------|--------|
| Auth entry → register form validation | Simulator |
| Login → accountNotFound message | Simulator + mock or test Firebase |
| Full register → verify → profile (needs SMTP) | **Physical + staging** |
| Identity upload → pending UI | Physical |
| Approved user login skip ID | Staging + approved test user |
| SOS button → confirmation → Firestore doc | Staging, approved user, rules deployed |
| Map loads presence | Staging |

### Priority 2 — Backend tests

| Suite | Tool |
|-------|------|
| `sendEmailAuthCode` / `verifyEmailAuthCode` | Firebase Functions emulator + mock SMTP |
| Firestore rules | `@firebase/rules-unit-testing` |
| Phone E164 in functions | Node test (extend `validate-auth.sh`) |

### QA manual checklist (minimum before any “working” claim)

See **Appendix A** at bottom of this file.

---

## 6. Automation needed

### Automate first (highest ROI)

| # | Automation | Purpose | Exists? |
|---|------------|---------|---------|
| A1 | **`scripts/validate-auth.sh`** in CI | Build + syntax + validation | ✅ partial — extend |
| A2 | **GitHub Actions: `ios-build.yml`** | Every PR: `xcodebuild` | ❌ |
| A3 | **GitHub Actions: `functions-lint.yml`** | `node --check`, rules compile | ❌ |
| A4 | **`scripts/check-secrets.sh`** | Block `.env`, keys in commits | ❌ |
| A5 | **`scripts/firestore-rules-test.sh`** | Rules unit tests | ❌ |
| A6 | **Branch guard script** | Warn if not on `cursor/*` for app work | ❌ |
| A7 | **QA smoke markdown generator** | Template from git diff → test list | ❌ |

### Automate second

| # | Automation | Purpose |
|---|------------|---------|
| A8 | Firebase emulator boot + auth smoke | Local without prod |
| A9 | TestFlight upload (manual trigger) | Release |
| A10 | SwiftLint / strict concurrency warnings | Quality |
| A11 | Duplicate `AuthValidation` vs JS E164 sync test | Single source of truth |

### Existing script gaps (`validate-auth.sh`)

- Does not run Swift unit tests (none exist)
- Does not validate Firestore rules
- Does not check Firebase deploy status
- Uses generic simulator destination (may fail in some environments)
- Phone/email tests duplicate Swift logic — can drift

---

## 7. Recommended next tasks (awaiting approval)

### Phase 0 — Founder / DevOps (no app code)

| # | Task | Owner |
|---|------|-------|
| 0.1 | Confirm test branch: **`cursor/account-auth-flow`** | Founder |
| 0.2 | Deploy `firestore.rules` | Founder |
| 0.3 | Configure SMTP + deploy email functions | Founder |
| 0.4 | Enable Email/Password in Firebase Console | Founder |
| 0.5 | Create **staging test user** + operator approval path | Founder |

### Phase 1 — QA infrastructure ✅ (branch `qa-automation-phase-1`)

| # | Task | Status | Notes |
|---|------|--------|-------|
| 1.1 | Add **IsraelaTests** target to Xcode | ✅ Done | `IsraelaTests` unit-test bundle, wired in scheme **ישראלה** |
| 1.2 | Implement `AuthValidationTests` | ✅ Done | Email, Israeli mobile, 6-digit codes, E.164 |
| 1.3 | Add GitHub Actions build workflow | ✅ Done | `.github/workflows/ios-ci.yml` — build + tests on non-`main` push/PR |
| 1.4 | Extend `scripts/validate-auth.sh` | ✅ Done | Calls `check-secrets.sh`, build, `xcodebuild test`; rules hook placeholder |
| 1.5 | Add `scripts/check-secrets.sh` | ✅ Done | Scans tracked files for SMTP keys, private keys, stray API keys |
| 1.6 | Manual QA report template | ⏸ Deferred | `reviews/qa-reports/` — Phase 2+ |

#### How to run Phase 1 checks locally

```bash
# Full pipeline (secrets + Node checks + build + unit tests)
./scripts/validate-auth.sh

# Secret scan only
./scripts/check-secrets.sh

# Unit tests only (after opening Xcode once to resolve packages, or use validate-auth)
xcodebuild -project Israela.xcodeproj -scheme "ישראלה" \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -derivedDataPath /tmp/israela-validate-build test \
  -only-testing:IsraelaTests
```

Override simulator if needed: `IOS_SIMULATOR="iPhone 17 Pro" ./scripts/validate-auth.sh`

**Does not replace:** device auth/SMS tests, deployed Firestore rules, or SMTP-backed email OTP (see Phase 0 / Phase 3).

### Phase 2 — Bug fixes (need explicit approval)

| # | Task | Touches auth? |
|---|------|----------------|
| 2.1 | Document/gate DEBUG simulator identity bypass | No logic change — banner or `#if` review |
| 2.2 | Fix or remove dead `isOperator()` / offline operator paths | **Needs approval** |
| 2.3 | Fix `identityGateView` `.approved` edge case | Minor routing |
| 2.4 | Sync `PRODUCT_BRIEF.md` with actual flow | Docs only |

### Phase 3 — Auth / Firebase (explicit Founder approval required)

| # | Task |
|---|------|
| 3.1 | E2E email OTP on device after SMTP |
| 3.2 | SMS/APNs device investigation |
| 3.3 | Merge `cursor/account-auth-flow` → `main` after QA PASS |

---

## 8. What NOT to do without approval

- Change authentication logic (`UserAccountService`, `EmailAuthService`, `PhoneAuthService`, `AppRootView` gates)
- Change Firestore schema or `firestore.rules`
- Remove DEBUG bypasses without replacement test strategy
- Mark auth/SOS/map as “working” without device + deployed rules evidence
- Push to `main` or deploy Firebase

---

## 9. Definition of done (QA)

A feature is **PASS** only when:

1. Tested on **correct branch** (`cursor/account-auth-flow` until merge)
2. **Physical iPhone** for auth/SMS/push/SOS (simulator insufficient for those)
3. **Firestore rules deployed** to target project
4. **Real Firebase Auth** session (no DEBUG identity bypass counted)
5. QA report filed in `reviews/qa-reports/YYYY-MM-DD-{branch}.md`
6. No P0/P1 open bugs for that flow

---

## Appendix A — Manual regression checklist (v1)

### Auth entry
- [ ] Cold launch → `AuthEntryView` (login + register)
- [ ] Register: invalid phone/email blocked
- [ ] Register: OTP send (email) — **BLOCKED if no SMTP**
- [ ] Login: no account → clear Hebrew error
- [ ] Login: approved user → no ID re-upload

### Identity
- [ ] Upload ID → pending screen
- [ ] Cannot reach Home while pending

### Permissions (after approval)
- [ ] Push, Always location, contacts — each gate works

### Server features (approved + rules deployed)
- [ ] Map shows area presence
- [ ] Friend request flow
- [ ] Chat send/receive
- [ ] SOS create → listener → push (second device ideal)

### Error UX
- [ ] Permission denied shows Hebrew + rules hint
- [ ] No Firebase session shows banner on Home

---

## Appendix B — Automation first recommendation

**Start with A1 + A2 + A3 + unit test target (1.1–1.3)** — ~1 day of work, no auth logic change, immediate value on every commit.

**Do not** invest in UI test automation until SMTP + rules deploy unblock manual E2E once.

---

*Waiting for Founder approval before any app code changes.*
