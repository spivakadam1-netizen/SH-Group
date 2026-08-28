---
name: blockers
description: "חסמים חוזרים — קרא לפני חקירה מאפס"
metadata:
  type: reference
---

# חסמים ידועים — Israela

| תאריך | הקשר | חסם | עקיפה |
|---|---|---|---|
| 2026-08 | WhatsApp OTP | Meta Business Verification לא הושלם | המייסד מעלה מסמכים מ-taxes.gov.il + בנק |
| 2026-08 | GitHub push | PAT ללא scope `workflow` | `docs/GITHUB_IOS_CI_RESTORE.md` או SSH |
| 2026-08 | TestFlight | CLI upload ללא ASC auth | Xcode Organizer ידני |
| 2026-07 | Firestore | Rules לא deployed | `firebase deploy --only firestore:rules` (באישור) |

**כלל:** חסם שדורש Adam — עצור בפורמט blocker protocol (מה ניסית · מה חוסם · 2 דרכים · מה צריך ממך).
