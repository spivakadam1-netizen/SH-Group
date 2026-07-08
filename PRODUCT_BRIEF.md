# ראיון פיתוח — ישראלה

> מסמך מקור אמת. סוכן 1 קורא לפני כל עבודה. סוכנים 2–3 לא סותרים אותו.
> **סטטוס תיאום:** `AGENT_STATUS.md` (עודכן 2026-07-07)

## חזון
אפליקציה לישראלים בחו"ל למצוא עזרה בסכנה — בגלל חוסר אכיפה משטרתית, אנטישמיות, חטיפות ואלימות.

## גבולות (כל הסוכנים)
- ⛔ לא מוסיפים פיצ'רים / לא משנים מבנה או כפתורים בלי אישור המשתמש
- ⛔ לא commit / push / deploy / פנייה לרשויות בלי אישור מפורש
- ✅ הצעות חדשות — טקסט בלבד, לא קוד

---

## ⚠️ חסם מערכתי (2026-07-07)

**מפה / חברים / SOS / צ'אט = Firestore = דורשים:**
1. `Auth.auth().currentUser != null` (לא כניסת פיתוח)
2. `identityVerificationStatus == approved` + `canEnterApplication == true`
3. `firestore.rules` deployed (כולל `publicPresence`, `friendRequests`, `chats`)
4. `publicPresence` נכתב מ-`AppLocationManager.syncPublicPresence` (רק למאושרים)

---

## זרימת משתמש

### נוכחי (בקוד)
```
פתיחה → 3 הרשאות (התראות, Always, אנשי קשר)
  → הרשמה / התחברות
  → SMS או מייל (6 ספרות)
  → ת.ז. → ממתין לאישור → בית
```

### מבוקש על ידי המשתמש (עדיין לא מיושם)
```
פתיחה → התחברות **או** הרשמה (מסכים נפרדים, לא מעורבבים)
  → אחר כך הרשאות / שאר הזרימה
```
**סטטוס:** ⏳ ממתין לאישור לשינוי זרימה

---

## משימות סוכן 1 — פיתוח iOS (כל הקוד)

### 🔴 עדיפות 0 — חיבור לשרת (חוסם הכל)
| # | משימה | סטטוס | הערות |
|---|--------|--------|--------|
| 0.1 | Deploy `firestore.rules` (publicPresence, friends, chats) | ⏳ | `firebase deploy --only firestore:rules` — **ממתין אישור** |
| 0.2 | SMTP Gmail → `functions/.env.israela-2e902` | ⏳ | `SMTP_PASS` ריק — **משתמש** |
| 0.3 | Deploy email functions אחרי SMTP | 🟡 | `sendEmailAuthCode`, `verifyEmailAuthCode` — functions קיימים, SMTP חסר |
| 0.4 | בדיקת end-to-end: מייל → 6 ספרות → Firebase Auth | ⏳ | אחרי 0.1–0.3 |
| 0.5 | הסבר/באנר: כניסת פיתוח ≠ שרת | 🟢 | `HomeView` + `FirestoreErrorMessages` |

### עדיפות 1 — יציבות וכניסה
| # | משימה | סטטוס | הערות |
|---|--------|--------|--------|
| 1.1 | קריסת `setAPNSToken` | 🟢 | לא קוראים ידנית — proxy בלבד |
| 1.2 | Build על iPhone | 🟢 | `Israela.xcodeproj` |
| 1.3 | ביצועים — listeners | 🟢 | |

### עדיפות 2 — onboarding
| # | משימה | סטטוס | הערות |
|---|--------|--------|--------|
| 2.1 | 3 הרשאות לפני auth | 🟢 | `OnboardingPermissionsFlowView` |
| 2.2 | דילוג «ברוכים הבאים» | 🟢 | |
| 2.3 | **פתיחה ישירה בהתחברות/הרשמה** | ⏳ | בקשת משתמש — לא מיושם |
| 2.4 | Always חובה | 🟢 | |

### עדיפות 3 — auth
| # | משימה | סטטוס | הערות |
|---|--------|--------|--------|
| 3.1 | הרשמה: שם, כינוי, טלפון, אימייל | 🟢 | |
| 3.2 | **אימות מייל — 6 ספרות OTP** | 🟡 | קוד + functions; SMTP חסר |
| 3.3 | SMS + reCAPTCHA + APNs | 🔴 | לא עובד על מכשיר — APNs/Firebase |
| 3.4 | כניסת פיתוח (DEBUG) | 🟢 | **לא מחבר לשרת** |
| 3.5 | reCAPTCHA UI (תיבה לבנה) | 🟢 | `RobotVerificationConsent` |
| 3.6 | בחירת SMS / מייל | 🟢 | `AuthMethodPicker` |

### עדיפות 4 — אימות זהות
| # | משימה | סטטוס | הערות |
|---|--------|--------|--------|
| 4.1 | העלאת מסמך → Storage | 🟢 | |
| 4.2 | מסכי ממתין/נדחה | 🟢 | |
| 4.3 | סנכרון אישור מ-Firestore | 🟡 | לבדוק אחרי auth אמיתי |

### עדיפות 5 — מיקום
| # | משימה | סטטוס | הערות |
|---|--------|--------|--------|
| 5.1 | Always + עיר/ישוב | 🟢 | |
| 5.2 | SOS — מיקום מיידי | 🟢 | `ensureCoordinateForSOS` |
| 5.3 | `syncPublicPresence` למאושרים | 🟢 | דורש auth+אישור |

### עדיפות 6 — מפה כללית
| # | משימה | סטטוס | הערות |
|---|--------|--------|--------|
| 6.1 | `publicPresence` + ספירה לפי עיר | 🟡 | קוד ✅ — **דורש rules deploy + auth** |
| 6.2 | הודעות שגיאה ברורות | 🟢 | |

### עדיפות 7 — חברים
| # | משימה | סטטוס | הערות |
|---|--------|--------|--------|
| 7.1 | הצעות / אישור / רשימה | 🟡 | קוד ✅ — **דורש auth + rules** |
| 7.2 | מפת חברים | 🟡 | |
| 7.3 | צ'אט (`FriendChatView`) | 🟡 | rules בקובץ, deploy חסר |

### עדיפות 8 — SOS
| # | משימה | סטטוס | הערות |
|---|--------|--------|--------|
| 8.1 | כפתור SOS + מיקום | 🟡 | מיקום תוקן; Firestore דורש auth |
| 8.2 | Push לעיר | 🟡 | `sendSosPushToArea` deployed |

### עדיפות 9 — Backend
| # | משימה | סטטוס | הערות |
|---|--------|--------|--------|
| 9.1 | Firestore rules | 🟡 | בקוד ✅, **deploy חסר** |
| 9.2 | `sendEmailAuthCode` / `verifyEmailAuthCode` | 🟡 | deployed, SMTP חסר |
| 9.3 | Storage rules | 🟢 | |
| 9.4 | פורטל מפעיל `/admin` | 🟢 | |
| 9.5 | deploy — רק באישור | 🔒 | |

### עדיפות 10 — UI/UX
| # | משימה | סטטוס | הערות |
|---|--------|--------|--------|
| 10.1 | עברית + RTL | 🟢 | |
| 10.2 | לא לשנות כפתורים בלי אישור | 🔒 | |

---

## קבצים חשובים (סוכן 1)

| נושא | קבצים |
|------|--------|
| Auth מייל | `EmailAuthService.swift`, `EmailCodeVerificationView.swift`, `SixDigitCodeField.swift` |
| Auth SMS | `PhoneAuthService.swift`, `AppPushNotificationManager.swift` |
| שרת / שגיאות | `FirestoreErrorMessages.swift`, `firestore.rules`, `functions/index.js` |
| מפה | `PeopleMapView.swift`, `AppLocationManager.syncPublicPresence` |
| חברים | `FriendsViews.swift`, `FriendChatView.swift` |
| SOS | `HomeView.swift` |
| זרימה | `AppLocationManager.swift` → `AppRootView` |

---

## לא בסוכן 1

| נושא | סוכן |
|------|------|
| מחקר רשויות | **2** |
| חבר נעלם + סкан אבטחה | **3** |

## 3 סוכנים מספיק: **1=קוד**, **2=מחקר**, **3=פיצ'ר+אבטחה**
