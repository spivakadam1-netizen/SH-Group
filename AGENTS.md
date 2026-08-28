# AGENTS.md — ישראלה (Israela)

> **קרא קובץ זה לפני כל משימה.**  
> זהו שלד הידע מהשיחות עם המייסד — מיועד לסוכני Cursor, Terminal, GitHub Copilot וכל AI שעובד על הריפו.

---

## 1. מה זה

**Israela** — אפליקציית iOS לישראלים בחו"ל: SOS, מפה (נוכחות ברמת אזור/מדינה), חברים, צ'אט.

| פריט | ערך |
|------|-----|
| Firebase project | `israela-2e902` |
| Bundle ID | `com.adamspivak.israela` |
| GitHub | `https://github.com/spivakadam1-netizen/SH-Group` |
| אתר | `https://israela-2e902.web.app` |
| תמיכה | `support@israelaapp.com` |
| Xcode scheme | `ישראלה` |
| Team ID | `6G56GX3LA8` |
| גרסה נוכחית | 1.0 (build 8) |
| מייסד / מפעיל | Adam — `spivakadam1@gmail.com` |

---

## 2. מבנה הריפו

```
ישראלה-פתח-אותי/
├── AGENTS.md              ← אתה כאן (handoff לסוכנים)
├── Israela/               ← כל קוד האפליקציה (Swift, Assets, plist)
├── IsraelaTests/          ← בדיקות יחידה
├── Israela.xcodeproj/
├── functions/             ← Cloud Functions (Node 20)
├── admin/public/          ← Hosting: תמיכה, privacy, terms, admin
├── scripts/               ← QA, deploy, validate-auth
├── architecture/          ← תיעוד ארכיטקטורה
├── FROZEN_FEATURES.md     ← פיצ'רים שלא נוגעים בלי אישור
├── DEVELOPMENT_WORKFLOW.md
└── .cursor/rules/         ← כללי Cursor (חובה)
```

**אל ת scatter קבצי Swift בשורש** — הכל תחת `Israela/`.

---

## 3. מצב נוכחי (עדכון: 2026-08-28)

### ✅ עובד / מוכן בקוד

- **אימות WhatsApp בלבד** — הרשמה והתחברות; מייל נשמר לפרופיל (לא OTP)
- **אין העלאת ת.ז.** — אישור אוטומטי אחרי הרשמה (`identityVerificationStatus: approved`)
- **מפה** — קластרים: עיר → מדינה (שם+מספר בתוך עיגול) → יבשת
- **QA** — `scripts/qa-checks.sh`, `scripts/validate-auth.sh`, `IsraelaTests`
- **אבטחה** — הוסר bypass קוד WhatsApp; `scripts/check-secrets.sh`
- **אתר** — `/support` (מייל בלבד), privacy/terms מעודכנים
- **Hosting + Functions** — deployed (ראה deploy למטה)

### 🔴 חסום על המייסד (לא קוד)

| # | מה | למה |
|---|-----|-----|
| 1 | **Meta Business Verification** | בלי זה אין תבנית OTP WhatsApp בפרודקשן |
| 2 | **תבנית `israela_verification`** | Authentication, עברית, `{{1}}` = קוד |
| 3 | **אמצעי תשלום Meta** | חובה ל-WABA |
| 4 | **TestFlight / App Store** | צילומי מסך + Submit |

### 🟡 ענף Git

- עבודה פעילה: `qa-automation-phase-1`
- **אל תדחוף ל-`main` בלי אישור מפורש**

---

## 4. זרימת אימות (WhatsApp בלבד)

```
AuthEntryView (Frozen FZ-001)
    ├── הרשמה → RegistrationView
    │       טופס (שם, כינוי, מייל, טלפון)
    │       → PhoneVerificationView (WhatsApp OTP)
    │       → finalizeRegistration (Cloud Function)
    │       → כניסה לאפליקציה
    │
    └── התחברות → LoginView
            מייל + טלפון (זיהוי חשבון)
            → PhoneVerificationView (WhatsApp OTP)
            → completeLogin
            → כניסה לאפליקציה
```

**קבוע:** `AuthValidation.usesWhatsAppOnlyVerification = true`  
**שרת:** `finalizeRegistration` דורש `phoneNumber` מאומת; מייל נשמר ב-Firestore (לא `emailVerified` OTP).

### קבצים מרכזיים

| אזור | קבצים |
|------|--------|
| UI אימות | `Israela/RegistrationView.swift`, `LoginView.swift`, `PhoneVerificationView.swift` |
| שירותים | `Israela/PhoneAuthService.swift`, `Israela/UserAccountService.swift` |
| ניתוב | `Israela/AppLocationManager.swift` (AppRootView) |
| שרת | `functions/index.js` — `sendPhoneAuthCode`, `verifyPhoneAuthCode`, `finalizeRegistration`, `verifyLoginCredentials` |

---

## 5. פקודות (Terminal)

```bash
# בנייה
xcodebuild -project Israela.xcodeproj -scheme "ישראלה" \
  -destination 'generic/platform=iOS' -configuration Release build

# QA מלא
./scripts/qa-checks.sh

# אימות auth + בדיקות
./scripts/validate-auth.sh

# Deploy functions (אחרי שינוי index.js)
firebase deploy --only functions

# Deploy אתר
firebase deploy --only hosting

# Deploy rules
firebase deploy --only firestore:rules
```

**Secrets (לעולם לא commit):** `functions/.env.israela-2e902`  
משתנים: `WHATSAPP_ACCESS_TOKEN`, `WHATSAPP_PHONE_NUMBER_ID`, `SMTP_*` (legacy email — לא בשימוש לאימות ראשי)

---

## 6. כללי עבודה (חובה)

1. קרא `FROZEN_FEATURES.md` לפני כל עריכה
2. עקוב אחר `DEVELOPMENT_WORKFLOW.md` (10 שלבים: הבנה → תוכנית → build → tests → דיווח)
3. **אל ת commit / push / deploy** בלי בקשה מפורשת מהמייסד
4. שינוי ב-Frozen — הצג: למה · קבצים · סיכון · **חכה לאישור**
5. דווח בסוף: **קבצים · בדיקות · סיכונים שנותרו**
6. אל תטען «סיימתי» בלי build/test מוכח

---

## 7. אינדקס תיעוד

| קובץ | תוכן |
|------|------|
| `PRODUCT_BRIEF.md` | חזון מוצר |
| `APP_STORE.md` | הגשה לחנות |
| `TESTFLIGHT_BETA.md` | בטא |
| `ADMIN_PORTAL.md` | פורטל admin |
| `architecture/overview.md` | ארכיטקטורה |
| `architecture/firebase.md` | Firestore, Functions |
| `architecture/swiftui.md` | Views, routing |
| `AGENT_STATUS.md` | סטטוס עדכני (עדכן אחרי משימה) |
| `memory/decisions.md` | החלטות (append only) |
| `tasks/backlog.md` | תור משימות |

---

## 8. Meta / WhatsApp (Setup)

- **Phone Number ID:** ב-`.env` (לא בריפו)
- **תבנית:** `israela_verification`, קטגוריה Authentication
- **אל תשתמש** ב-"Become a Tech Provider"
- **אל תדביק Access Token בצ'אט** — revoke + regenerate אם דלף

---

## 9. Handoff בין סוכנים (GitHub)

אחרי כל משימה משמעותית:

1. עדכן `AGENT_STATUS.md` (מה נעשה · מה חסום · branch)
2. הוסף שורה ל-`memory/decisions.md` אם יש החלטה חדשה
3. Commit + push לענף עבודה (רק אם המייסד ביקש)
4. PR ל-`main` רק אחרי QA ירוק + אישור

**Prompt לסוכן חדש בטרמינל:**

```
קרא AGENTS.md, FROZEN_FEATURES.md, DEVELOPMENT_WORKFLOW.md.
עבוד על branch qa-automation-phase-1.
הרץ ./scripts/validate-auth.sh לפני שאתה מדווח סיום.
```

---

## 10. מה לא לעשות

- ❌ Dev bypass / קוד OTP קבוע
- ❌ Refactor של Frozen בלי אישור
- ❌ Commit של `.env`, build/, secrets
- ❌ Force push ל-main
- ❌ שינוי UX של AuthEntryView (FZ-001) בלי unfreeze

---

*עודכן: 2026-08-28 — handoff מהשיחות Cursor.*
