# פורטל אישור משתמשים — ישראלה

## כתובת הגישה

לאחר פריסה ל-Firebase Hosting:

**https://israela-2e902.web.app/admin**

(או: **https://israela-2e902.firebaseapp.com/admin**)

## כניסת מפעיל

הפורטל משתמש ב-Google Sign-In. רק אימייל שמופיע במשתנה הסביבה
`OPERATOR_EMAILS` מקבל הרשאת `operator` בצד השרת. אין PIN משותף.

## איך זה עובד

1. פותחים את הקישור `/admin` בדפדפן (מחשב או טלפון)
2. נכנסים עם חשבון Google מורשה
3. מוצגים כל המשתמשים שממתינים לאישור אחרי העלאת ת.ז./דרכון
4. לוחצים **אשר** או **דחה** — הפעולה מתבצעת בשרת (מוצפן דרך Firebase)

## פריסה

```bash
cd "/Users/adamspivak/Desktop/ישראלה-פתח-אותי"
firebase deploy --only hosting,functions,firestore:rules,storage
```

## הגדרות Firebase Console (חובה)

1. **Authentication → Sign-in method → Google** — **Enable** (חובה לפורטל admin)
2. **Authentication → Sign-in method → Phone** — Enable (לאפליקציית iOS)
3. **Authentication → Settings → Authorized domains** — ודא שמופיעים:
   - `israela-2e902.web.app`
   - `israela-2e902.firebaseapp.com`
   - `localhost` (לפיתוח)
4. **functions/.env.israela-2e902** — `OPERATOR_EMAILS=spivakadam1@gmail.com` ואז `firebase deploy --only functions`
5. לבדיקה בסימulator: **Phone numbers for testing** — הוסף מספר + קוד קבוע

## פתרון בעיות כניסה

| שגיאה | מה לעשות |
|--------|-----------|
| `auth/internal-error` | הפעל Google Sign-In ב-Console; נסה Chrome |
| `auth/operation-not-allowed` | Google Sign-In לא מופעל |
| `functions/permission-denied` | פרוס functions עם OPERATOR_EMAILS |
| חוזר למסך כניסה אחרי Google | ודא שהמייל ב-OPERATOR_EMAILS ופרוס functions |

## אבטחה

- האימייל המאומת נבדק ב-Cloud Function מול allowlist בצד השרת
- רק חשבון Google מורשה מקבל custom claim מסוג `operator`
- רק token עם הרשאת `operator` יכול לראות ולאשר משתמשים
- תמונות ת.ז. נטענות דרך signed URLs זמניים (5 דקות)
- כל החלטה נרשמת ביומן ביקורת ותמונת המסמך נמחקת לאחר ההחלטה
