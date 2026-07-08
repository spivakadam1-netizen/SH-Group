# QA Brain — ישראלה AI Company

> Test strategy, environments, and quality gates.

## QA gate (Rule 10)

No merge to `main` without QA **PASS** report in `reviews/qa-reports/`.

## Test environments

| Environment | Use |
|-------------|-----|
| Simulator | UI flow, build smoke |
| Physical iPhone | SMS, push, location Always, SOS |
| Firebase prod `israela-2e902` | Integration (no mock server) |

## Auth test matrix

| Case | Expected |
|------|----------|
| New register | Profile → ID upload → pending |
| Login approved | No ID upload → home (after permissions) |
| Login no account | Error: register instead |
| Pending user | Waiting screen, no map/SOS |
| Unauthenticated | Auth entry only |

## Server-dependent tests

Mark **BLOCKED** (not FAIL) when:

- Rules not deployed
- SMTP not configured
- User not operator-approved

Document exact user action in report.

## Bug report format

```markdown
## Bug: <title>
- Branch: cursor/...
- Steps: 1. 2. 3.
- Expected:
- Actual:
- Severity: P0/P1/P2
- Owner: ios-1 | ios-2 | backend
```

## Memory duty

Update **`memory/bugs-history.md`** for every confirmed bug.

## Report template path

`reviews/qa-reports/YYYY-MM-DD-<branch>.md`
