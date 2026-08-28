# סטטוס סוכנים — ישראלה

> **קרא `AGENTS.md` לפני עבודה.** עדכן קובץ זה אחרי משימות משמעותיות.

**עדכון אחרון:** 2026-08-28  
**Branch פעיל:** `qa-automation-phase-1`  
**Remote:** `spivakadam1-netizen/SH-Group`

---

## מצב מוצר (snapshot)

| נושא | סטטוס |
|------|--------|
| אימות הרשמה/התחברות | WhatsApp OTP בלבד (מייל = פרופיל) |
| אישור משתמש | אוטומטי — בלי ת.ז. |
| מפה | קластרים: עיר / מדינה / יבשת |
| QA automation | `qa-checks.sh`, `validate-auth.sh`, `IsraelaTests` |
| Bypass OTP | הוסר (client + server) |
| אתר hosting | deployed — support, privacy, terms |
| WhatsApp OTP production | 🔴 חסום — Meta Business Verification |
| TestFlight / App Store | 🟡 ממתין build + screenshots |

---

## מבנה קוד (2026-08-26)

כל קוד האפליקציה ב-**`Israela/`** (לא בשורש הריפו).

---

## חסימות על המייסד

1. Meta Business Verification + תבנית `israela_verification`
2. אמצעי תשלום WABA
3. העלאה ל-TestFlight / App Store Review

---

## Deploy אחרון (ידוע)

- `finalizeRegistration`, `verifyLoginCredentials` — functions
- `admin/public` — hosting (privacy WhatsApp-only)

---

## היסטוריה (ארכיון)

<details>
<summary>סיכום ישן (2026-07) — לא רלוונטי לאימות הנוכחי</summary>

- בעבר: אימות מייל OTP + WhatsApp, Dev bypass, SMS reCAPTCHA
- הוחלף ב: WhatsApp-only, אין bypass, אין העלאת ת.ז.

</details>

---

## CI workflow (2026-08-28)

\`.github/workflows/ios-ci.yml\` omitted from pushed history (PAT without \`workflow\` scope). Restore: [docs/GITHUB_IOS_CI_RESTORE.md](docs/GITHUB_IOS_CI_RESTORE.md).
