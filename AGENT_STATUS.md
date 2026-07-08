# סטטוס סוכנים — ישראלה

> קובץ תיאום משותף. **כל סוכן קורא לפני עבודה ומעדכן אחרי.**
> **רשימת משימות מלאה:** `PRODUCT_BRIEF.md`

## חזון
אפליקציה לישראלים בחו"ל למצוא עזרה בסכנה (חוסר אכיפה, אנטישמיות, חטיפות, אלימות).

## גבולות (כל הסוכנים)
- ⛔ לא מוסיפים פיצ'רים / לא משנים מבנה או כפתורים בלי אישור המשתמש
- ⛔ לא commit / push / deploy / פנייה לרשויות בלי אישור מפורש
- ✅ הצעות — טקסט בלבד

---

## 🔴 סיכום שיחה אחרונה (2026-07-07) — קרא קודם

### מה המשתמש מדווח
- **SMS לא עובד** על iPhone (reCAPTCHA / APNs)
- **מייל לא מגיע** (קוד 6 ספרות)
- **מפה, חברים, SOS** — «עבד אתמול, לא עובד היום»
- רוצה **מסך ראשון = התחברות/הרשמה** (לא לערבב הרשמה עם התחברות)
- רוצה **6 ספרות אקראיות במייל** לאימות

### שורש הבעיה (לא באג UI בודד)
רוב פיצ'רי השרת **דורשים Firebase Auth אמיתי + חשבון מאושר + Rules/Functions מעודכנים**:

```
כניסת פיתוח (Dev Bypass)
  → אין Firebase Auth
  → Firestore דוחה: מפה, חברים, SOS, צ'אט

Firestore Rules לא deployed
  → publicPresence / friendRequests / chats חסומים

SMTP_PASS ריק
  → sendEmailAuthCode לא שולח מייל
  → אי אפשר התחברות אמיתית במייל
```

### מה כבר תוקן בקוד (לא committed)
| נושא | קובץ | סטטוס |
|------|------|--------|
| קריסת `setAPNSToken` | `AppPushNotificationManager` | ✅ הוסר — proxy בלבד |
| SOS בלי מיקום | `AppLocationManager`, `HomeView` | ✅ refresh + ensureCoordinate |
| אימות מייל 6 ספרות | `EmailAuthService`, `EmailCodeVerificationView` | ✅ Cloud Functions |
| Functions deployed | `sendEmailAuthCode`, `verifyEmailAuthCode` | ✅ us-central1 |
| Rules — emailVerified בהרשמה | `firestore.rules` | ✅ בקוד, **לא deployed** |
| הודעות שגיאת שרת | `FirestoreErrorMessages`, `HomeView` banner | ✅ |
| reCAPTCHA UI | `RobotVerificationConsent` | ✅ |
| מפה → `publicPresence` | `PeopleMapView` | ✅ (דורש auth+rules) |

### מה **חסום על המשתמש** (לא קוד)
| # | פעולה | למה |
|---|--------|-----|
| A | מלא `SMTP_PASS` ב-`functions/.env.israela-2e902` | Gmail App Password |
| B | `firebase deploy --only firestore:rules` | Rules חדשים בשרת |
| C | `firebase deploy --only functions:sendEmailAuthCode,functions:verifyEmailAuthCode` | אחרי SMTP |
| D | Firebase Console → Email/Password מופעל | אימות מייל |
| E | APNs Key Production ב-Firebase | SMS (אופציונלי) |
| F | **לא** כניסת פיתוח — התחברות מייל אמיתית | חיבור לשרת |

### פרויקט Firebase
- **Project:** `israela-2e902`
- **Bundle ID:** `com.adamspivak.israela`
- **Xcode:** `Israela.xcodeproj` (scheme «ישראלה»)
- **Team ID:** `6G56GX3LA8`
- **APNs Key ID:** `YU44RK4GA9`

---

## סוכן 1 — פיתוח שוטף (שעתי)

**Repo:** `spivakadam1-netizen/israela` · **הוראות:** `agents/sokhen-1-pituah-shati.md`

### 🎯 מיקוד עכשיו (בסדר)
1. **🔴 חיבור לשרת** — ודא שהמשתמש לא ב-dev bypass; deploy rules; SMTP
2. **🔴 אימות מייל** — 6 ספרות עובדות end-to-end על iPhone
3. **🟡 SMS** — APNs + reCAPTCHA (משני לאימות מייל)
4. **🟡 זרימת פתיחה** — משתמש רוצה התחברות/הרשמה ראשון (לא onboarding לפני)
5. **🟢 SOS מיקום** — נבדק אחרי auth אמיתי
6. **🟢 מפה + חברים** — נבדק אחרי rules deploy + auth

### אל תבזבז זמן על
- פיצ'רים חדשים
- שינוי UI/כפתורים בלי בקשה
- commit/push/deploy בלי אישור (הצע פקודות למשתמש)

### מחזור 3 — 🟡 בתהליך (2026-07-07)
- אימות מייל OTP + Cloud Functions
- תיקון קריסת APNs
- תיקון SOS location
- באנר «אין חיבור לשרת» בכניסת פיתוח
- **ממתין:** SMTP + deploy rules + בדיקת משתמש

### מחזור 2 — ✅ (2026-07-05)
- `PostOnboardingAuthFlowView`, GitHub push, threading fixes

### עודכן: 2026-07-07

---

## סוכן 2 — רשויות חוק (שבועי)

**הוראות:** `agents/sokhen-2-rashuyot-chok.md`

### משימה (לא קוד)
מחקר מדינות מזרח + דרום אמריקה — API רשויות, טיוטות פנייה. ⛔ בלי קשר ישיר.

### סטטוס
- **מדינות שנבדקו:** —
- **ממתין לאישור פנייה:** לא
- **עודכן:** —

---

## סוכן 3 — חבר נעלם + אבטחה (כל 4 שעות)

**הוראות:** `agents/sokhen-3-chaver-naalam-avtacha.md`

### משימה (מאושר — לא סוכן 1)
- כפתור "חבר נעלם" + תמונה + שם + התראה לעיר/אי/יישוב
- אחר כך: סкан אבטחה שוטף

### סטטוס
- **שלב:** ממתין — סוכן 1 מסיים **חיבור לשרת** קודם
- **הערה:** חברים/מפה לא יעבדו בלי Firebase Auth + rules
- **עודכן:** 2026-07-07

---

## טבלת תיאום

| סוכן | תדירות | תפקיד | מיקוד עכשיו |
|------|---------|--------|-------------|
| 1 | כל שעה | **כל הקוד** | שרת + מייל + auth |
| 2 | שבועי | מחקר רשויות | המתנה |
| 3 | כל 4 ש | חבר נעלם + אבטחה | המתנה ליציבות שרת |

**לא צריך סוכן 4.**
