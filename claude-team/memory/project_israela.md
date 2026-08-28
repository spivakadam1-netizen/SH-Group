---
name: project-israela
description: "Israela iOS app — Firebase israela-2e902, WhatsApp auth, SOS/map/friends"
metadata:
  type: project
---

# פרויקט Israela

**למה:** אפליקציית בטיחות לישראלים בחו"ל — SOS, מפה, חברים.

**איך ליישם:**
- קוד: `Israela/` (SwiftUI)
- שרת: `functions/index.js`
- אימות: WhatsApp OTP בלבד (`AuthValidation.usesWhatsAppOnlyVerification`)
- Firebase: `israela-2e902`
- Bundle: `com.adamspivak.israela`
- Scheme Xcode: `ישראלה`

**Frozen:** `AuthEntryView` (FZ-001) — לא לשנות בלי unfreeze.

**חסימה עיקרית:** Meta Business Verification ל-WhatsApp OTP בפרודקשן.

**QA:** `./scripts/validate-auth.sh` לפני כל דיווח «סיימתי».

**Deploy:** רק באישור Adam — `firebase deploy`, TestFlight, App Store.

קישור: [[AGENTS.md]]
