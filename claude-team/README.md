# צוות 8 סוכנים — Israela

## התקנה (בוצעה אוטומטית אפשרית)

```bash
./scripts/install-claude-team.sh
```

מעתיק מ-`~/Downloads/claude-agent-team-starter/agents/` ל-`~/.claude/agents/`

## הקבצים

| קובץ | תפקיד |
|------|--------|
| `gonibot.md` | Plan → Build → Review |
| `driverbot.md` | מה הצעד הבא (read-only) |
| `maestrobot.md` | בריף בוקר / אג'נדה |
| `trainerbot.md` | הכשרת סוכן חדש |
| `reviewbot.md` | QA על הסוכנים |
| `fixerbot.md` | תיקון drift בטוח |
| `designerbot.md` | פישוט הודעות |
| `backupbot.md` | ZIP + commit מקומי |

## זיכרון Israela

`claude-team/memory/` → `.claude/memory/` בהתקנה

## בדיקה

Claude Code בתיקיית הפרויקט → «גוניבוט»
