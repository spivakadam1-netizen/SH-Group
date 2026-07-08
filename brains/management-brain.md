# Management Brain — ישראלה AI Company

> Shared knowledge for Manager, Tech Lead coordination, and Claude Code + Cursor workflow.

## Workflow: Claude Code + Cursor

| Tool | Best for |
|------|----------|
| **Cursor** | Live pairing with user, iOS simulator, quick fixes, MCP/browser |
| **Claude Code** | Multi-file refactors, doc generation, review passes, scripted tasks |

**Handoff pattern:** Manager assigns → developer implements in Cursor branch → Claude Code review doc → QA on device → merge proposal to user.

## Operating cadence

1. Manager reads all task boards at session start.
2. One active task per developer branch when possible.
3. Blocked items go to `tasks/blocked.md` with owner (user vs agent).
4. Never parallel-merge to `main`.

## Priority framework

| Level | Meaning |
|-------|---------|
| **P0** | Blocks all users (rules not deployed, SMTP, auth broken) |
| **P1** | Core flow (register/login/identity) |
| **P2** | Features after approval (map, SOS, friends) |
| **P3** | Polish, TestFlight, docs |

## Escalation ladder

```
Developer → Tech Lead → Manager → User
QA blocked on env → Manager → User (with exact commands)
Product ambiguity → Product → Manager → User
```

## Git policy

- Remote: `https://github.com/spivakadam1-netizen/SH-Group.git`
- Branch prefix: `cursor/` for agent work
- **Never push to `main` directly**
- Merge only after: QA PASS + Code Review APPROVE + user OK

## Key blockers (standing)

| Blocker | Owner | Action |
|---------|-------|--------|
| Firestore rules not deployed | User | `firebase deploy --only firestore:rules` |
| SMTP empty | User | `SMTP_PASS` in local `.env` |
| GitHub push auth | User | PAT or SSH in Terminal |
| Operator approval | User | Admin UI / `reviewIdentity` |

## Reports location

- Manager: `reviews/manager-reports/`
- QA: `reviews/qa-reports/`
- Code: `reviews/code-reviews/`

## Memory duties (Manager)

- **`memory/decisions.md`** — every important decision
- Ensure other agents update their memory files when done
