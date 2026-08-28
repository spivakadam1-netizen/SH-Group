# AGENTS.md — ישראלה (Israela)

> **קרא לפני כל משימה** — Cursor, Claude Code, Terminal, GitHub Copilot.

---

## 1. מה זה

**Israela** — iOS לישראלים בחו"ל: SOS, מפה, חברים, צ'אט.

| פריט | ערך |
|------|-----|
| Firebase | `israela-2e902` |
| Bundle ID | `com.adamspivak.israela` |
| GitHub | https://github.com/spivakadam1-netizen/SH-Group |
| אתר | https://israela-2e902.web.app |
| תמיכה | support@israelaapp.com |
| Xcode scheme | `ישראלה` |
| Team ID | `6G56GX3LA8` |
| גרסה | 1.0 (build 8) |
| מייסד | Adam — spivakadam1@gmail.com |

---

## 2. מבנה הריפו

```
Israela/              ← כל קוד Swift + Assets
IsraelaTests/
Israela.xcodeproj/
functions/            ← Cloud Functions
admin/public/         ← Hosting
scripts/              ← QA, install-claude-team
claude-team/          ← 8 סוכנים + memory
agents/               ← סוכני AI-Company (legacy)
AGENTS.md             ← אתה כאן
CLAUDE.md             ← Claude Code auto-load
```

---

## 3. מצב נוכחי (2026-08-28)

| נושא | סטטוס |
|------|--------|
| אימות | **WhatsApp OTP בלבד** (מייל = פרופיל) |
| אישור משתמש | אוטומטי — בלי ת.ז. |
| QA | `./scripts/validate-auth.sh`, `IsraelaTests` |
| WhatsApp production | 🔴 Meta Business Verification |
| TestFlight | 🟡 ממתין |

---

## 4. אימות (WhatsApp בלבד)

```
הרשמה: טופס → WhatsApp OTP → finalizeRegistration → אפליקציה
התחברות: מייל+טלפון → WhatsApp OTP → completeLogin
```

קבצים: `Israela/RegistrationView.swift`, `LoginView.swift`, `PhoneAuthService.swift`, `functions/index.js`

---

## 5. פקודות

```bash
./scripts/validate-auth.sh
./scripts/install-claude-team.sh    # התקנת 8 סוכנים ל-Claude Code
xcodebuild -project Israela.xcodeproj -scheme "ישראלה" build
firebase deploy --only functions    # רק באישור
```

---

## 6. כללים

1. קרא `FROZEN_FEATURES.md` לפני עריכה
2. `DEVELOPMENT_WORKFLOW.md` — 10 שלבים
3. **לא commit/push/deploy** בלי אישור Adam
4. Frozen — 4 שלבי אישור לפני שינוי
5. דווח: קבצים · בדיקות · סיכונים

---

## 7. שני מערכות סוכנים

### A) צוות Claude Code (8) — `claude-team/`

גוניבוט, נהגבוט, מנצחבוט, הכשרבוט, מבקרבוט, מתקןבוט, מעצבבוט, גיבויבוט  
מקור: `~/Downloads/claude-agent-team-starter` → `./scripts/install-claude-team.sh`

### B) AI Company (8) — `agents/` + `AI-COMPANY.md`

Manager, Tech Lead, iOS×2, Backend, QA, Code Review, Product  
+ 3 סוכנים עבריים (`sokhen-*`)

---

## 8. Prompt לסוכן חדש

```
קרא CLAUDE.md + AGENTS.md + claude-team/memory/MEMORY.md.
עבוד על branch qa-automation-phase-1.
הרץ ./scripts/validate-auth.sh לפני סיום.
אל תcommit בלי אישור.
```

---

## 9. Meta / WhatsApp

- תבנית: `israela_verification` (Authentication, עברית)
- חסום: Business Verification + תשלום WABA
- אל תדביק Access Token בצ'אט

---

*עודכן: 2026-08-28*
