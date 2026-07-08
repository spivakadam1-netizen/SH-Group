# Israela AI Software Company — Workspace

> Claude Code + Cursor multi-agent workflow. **Documentation only** in this tree.

## Company rules

1. Every agent reads **its agent file** before working.
2. Every agent reads **its brain file** before working.
3. Every agent updates **`memory/lessons-learned.md`** after finishing work.
4. Developers update **`memory/coding-patterns.md`** when discovering better patterns.
5. QA updates **`memory/bugs-history.md`** after finding bugs.
6. Manager updates **`memory/decisions.md`** after important decisions.
7. Product updates **`memory/user-preferences.md`** when user gives preferences.
8. **No agent pushes directly to `main`.**
9. **Every code change on a separate branch** (`cursor/*`).
10. **QA reviews** developer work before merge.
11. **Code Reviewer approves** before merge.
12. **Manager** decides priority and assigns tasks.
13. Unsure agent → **ask Manager**.
14. Unsure Manager → **ask user**.

## Directory map

```
agents/          Who does what (8 roles)
brains/          Shared knowledge per function
memory/          Persistent learning & decisions
tasks/           backlog · in-progress · done · blocked
reviews/         QA, code review, manager reports
architecture/    System design deep dives
```

## Agents

| Agent | File | Brain |
|-------|------|-------|
| Manager | `agents/manager.md` | `brains/management-brain.md` |
| Tech Lead | `agents/tech-lead.md` | `brains/developers-brain.md` + `architecture-brain.md` |
| iOS Dev 1 (auth) | `agents/ios-developer-1.md` | `brains/developers-brain.md` |
| iOS Dev 2 (features) | `agents/ios-developer-2.md` | `brains/developers-brain.md` |
| Backend | `agents/backend-firebase.md` | `brains/developers-brain.md` |
| QA | `agents/qa.md` | `brains/qa-brain.md` |
| Code Reviewer | `agents/code-reviewer.md` | `brains/developers-brain.md` |
| Product | `agents/product.md` | `brains/product-brain.md` |

## Merge pipeline

```
Developer (cursor/*) → QA PASS → Code Review APPROVE → Manager → User OK → merge main
```

## Legacy docs

- `PRODUCT_BRIEF.md` — product detail
- `AGENT_STATUS.md` — live session status (still updated by Manager)
