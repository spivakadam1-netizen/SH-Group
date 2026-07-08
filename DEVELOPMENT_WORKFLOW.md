# Development Workflow — ישראלה

> **Effective 2026-07-08.** Every AI agent and developer follows this for coding tasks.

## 10-step workflow

| Step | Action |
|------|--------|
| 1 | **Understand** — Parse request, check `FROZEN_FEATURES.md`, note forbidden scope |
| 2 | **Plan** — Explain what will change and why |
| 3 | **Approve** — Wait for Founder if significant (see below) |
| 4 | **Implement** — Smallest correct diff |
| 5 | **Build** — Must succeed before reporting done |
| 6 | **Test** — Run all available automated checks |
| 7 | **Fix** — Resolve failures/warnings introduced by this task |
| 8 | **Self-review** — Critique own diff before handoff |
| 9 | **Report** — Files changed · tests performed · remaining risks |
| 10 | **Verify** — Never say "complete" without build + test evidence |

## When to wait for approval (step 3)

Wait before implementing if **any** of these apply:

- Touches a **Frozen** feature (always — see `FROZEN_FEATURES.md`)
- Changes auth logic, Firebase rules, Firestore schema, or app UI/routing
- More than ~3 files or architectural impact
- New dependencies, CI changes, or deploy-related work
- User explicitly said "plan first" or "approval required"

Small fixes (typo in comment, single-line bug in non-Frozen code) may proceed after a one-line plan unless user said otherwise.

## Build & test commands (this repo)

```bash
# Full pipeline (preferred)
./scripts/validate-auth.sh

# Build only
xcodebuild -project Israela.xcodeproj -scheme "ישראלה" \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -derivedDataPath /tmp/israela-validate-build build

# Unit tests only
xcodebuild -project Israela.xcodeproj -scheme "ישראלה" \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -derivedDataPath /tmp/israela-validate-build test \
  -only-testing:IsraelaTests

# Secret scan
./scripts/check-secrets.sh
```

Override simulator: `IOS_SIMULATOR="iPhone 17 Pro" ./scripts/validate-auth.sh`

## Completion report template

```markdown
## Files changed
- path/to/file — brief description

## Tests performed
- [ ] `./scripts/validate-auth.sh` — pass/fail + log path if fail
- [ ] Other: …

## Remaining risks
- …
```

## Related policies

- **Feature Freeze:** `FROZEN_FEATURES.md`
- **QA scope:** `QA_AUTOMATION_PLAN.md`
- **Company rules:** `AI-COMPANY.md`
