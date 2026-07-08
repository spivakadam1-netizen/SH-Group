const admin = require("firebase-admin");
const crypto = require("crypto");
const {logger} = require("firebase-functions");
const {onDocumentCreated} = require("firebase-functions/v2/firestore");
const {onCall, HttpsError} = require("firebase-functions/v2/https");

admin.initializeApp();

const db = admin.firestore();
const messaging = admin.messaging();

function loadOperatorEmails() {
  const raw = String(process.env.OPERATOR_EMAILS || "").trim();
  if (!raw) {
    return new Set();
  }
  return new Set(
    raw.split(",").map((value) => normalizeEmail(value)).filter(Boolean),
  );
}

function loadOperatorPhones() {
  const raw = String(process.env.OPERATOR_PHONES || "").trim();
  if (!raw) {
    return new Set();
  }
  return new Set(
    raw.split(",").map((value) => normalizePhone(value)).filter(Boolean),
  );
}

exports.sendSosPushToArea = onDocumentCreated("sosAlerts/{alertId}", async (event) => {
  const snapshot = event.data;
  if (!snapshot) {
    return;
  }

  const alertId = event.params.alertId;
  const alert = snapshot.data();

  if (alert.status !== "active" || alert.requiresPush !== true) {
    logger.info("Skipping SOS push because alert is not active or does not require push.", {alertId});
    return;
  }

  const createdByUserId = String(alert.createdByUserId || "");
  if (createdByUserId) {
    const creatorDoc = await db.collection("users").doc(createdByUserId).get();
    const creator = creatorDoc.data() || {};
    if (creator.identityVerificationStatus !== "approved" || creator.canEnterApplication !== true) {
      await markPushResult(alertId, 0, 0, "creator-not-approved");
      return;
    }
  }

  const area = String(alert.notificationTargetArea || alert.area || "").trim();
  const targetKey = String(alert.notificationTargetKey || "").trim();

  if (!area && !targetKey) {
    await markPushResult(alertId, 0, 0, "missing-target");
    return;
  }

  const userDocsById = new Map();

  if (targetKey) {
    const keySnapshot = await db.collection("users")
      .where("pushAreaKey", "==", targetKey)
      .get();
    keySnapshot.forEach((userDoc) => userDocsById.set(userDoc.id, userDoc));
  }

  if (area) {
    const areaSnapshot = await db.collection("users")
      .where("pushArea", "==", area)
      .get();
    areaSnapshot.forEach((userDoc) => userDocsById.set(userDoc.id, userDoc));
  }

  const tokens = [];
  userDocsById.forEach((userDoc) => {
    if (userDoc.id === createdByUserId) {
      return;
    }

    const user = userDoc.data();
    if (user.identityVerificationStatus !== "approved" || user.canEnterApplication !== true) {
      return;
    }

    const token = typeof user.fcmToken === "string" ? user.fcmToken.trim() : "";
    const notificationsAllowed = user.notificationsAuthorized !== false;
    const canReceiveSOS = user.canReceiveSOS !== false;

    if (token && notificationsAllowed && canReceiveSOS) {
      tokens.push(token);
    }
  });

  const uniqueTokens = [...new Set(tokens)];
  if (uniqueTokens.length === 0) {
    await markPushResult(alertId, 0, 0, "no-recipients");
    return;
  }

  const title = String(alert.notificationTitle || "ישראלי/ת בצרה בואו לעזור!");
  const body = String(alert.notificationBody || "לחץ לפתיחת מפת העזרה");
  let successCount = 0;
  let failureCount = 0;

  for (const tokenBatch of chunk(uniqueTokens, 500)) {
    const response = await messaging.sendEachForMulticast({
      tokens: tokenBatch,
      notification: {
        title,
        body,
      },
      data: {
        type: "sos",
        alertId,
        area,
        targetKey,
        createdByUserId,
      },
      apns: {
        payload: {
          aps: {
            sound: "default",
            badge: 1,
          },
        },
      },
    });

    successCount += response.successCount;
    failureCount += response.failureCount;
  }

  await markPushResult(alertId, successCount, failureCount, "sent");
  logger.info("SOS push sent.", {alertId, area, targetKey, successCount, failureCount});
});

exports.authenticateOperator = onCall(async (request) => {
  if (!request.auth?.uid) {
    throw new HttpsError("unauthenticated", "יש להתחבר עם אימות SMS לפני כניסת מפעיל.");
  }

  const uid = request.auth.uid;
  const userDoc = await db.collection("users").doc(uid).get();
  if (!userDoc.exists) {
    throw new HttpsError("permission-denied", "לא נמצא פרופיל משתמש.");
  }

  const data = userDoc.data() || {};
  const email = String(data.email || data.loginEmail || "");
  const phone = String(data.phone || data.loginPhone || "");

  if (!isValidOperator(email, phone)) {
    throw new HttpsError("permission-denied", "אין הרשאת מפעיל.");
  }

  const authPhone = request.auth.token.phone_number;
  if (authPhone) {
    const normalizedAuth = normalizePhoneFromE164(authPhone);
    const normalizedProfile = normalizePhone(phone);
    if (normalizedAuth && normalizedProfile && normalizedAuth !== normalizedProfile) {
      throw new HttpsError("permission-denied", "מספר הטלפון לא תואם לחשבון המפעיל.");
    }
  }

  await admin.auth().setCustomUserClaims(uid, {operator: true});
  return {success: true, uid};
});

exports.submitIdentityForReview = onCall(async (request) => {
  if (!request.auth?.uid) {
    throw new HttpsError("unauthenticated", "יש להתחבר לפני שליחת מסמך.");
  }

  const userId = request.auth.uid;
  const storagePath = String(request.data?.storagePath || "").trim();
  const expectedPath = `identity/${userId}/document.jpg`;

  if (storagePath !== expectedPath) {
    throw new HttpsError("permission-denied", "נתיב הקובץ לא תקין.");
  }

  const bucket = admin.storage().bucket();
  const file = bucket.file(storagePath);
  const [exists] = await file.exists();
  if (!exists) {
    throw new HttpsError(
      "failed-precondition",
      "הקובץ לא נמצא בשרת. ודא שההעלאה הסתיימה ונסה שוב.",
    );
  }

  const [metadata] = await file.getMetadata();
  const fileSize = Number(metadata?.size || 0);
  if (!fileSize) {
    throw new HttpsError("failed-precondition", "הקובץ שהועלה ריק.");
  }

  const userDoc = await db.collection("users").doc(userId).get();
  const status = String(userDoc.data()?.identityVerificationStatus || "notSubmitted");
  if (status === "approved") {
    throw new HttpsError("failed-precondition", "המשתמש כבר מאושר.");
  }
  if (status === "pending") {
    throw new HttpsError("failed-precondition", "המסמך כבר ממתין לאישור.");
  }

  const identityDocumentType = String(request.data?.identityDocumentType || "").trim();
  const allowedDocumentTypes = new Set(["idCard", "passport", "license"]);

  await db.collection("users").doc(userId).set({
    identityDocumentSelected: true,
    identityVerificationStatus: "pending",
    canEnterApplication: false,
    identityUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
    identitySubmittedAt: admin.firestore.FieldValue.serverTimestamp(),
    identityImageStoragePath: storagePath,
    identityImageContentType: metadata?.contentType || "image/jpeg",
    identityImageStorage: "firebaseStorage",
    identityImageURL: admin.firestore.FieldValue.delete(),
    ...(allowedDocumentTypes.has(identityDocumentType) ?
      {identityDocumentType} :
      {}),
  }, {merge: true});

  return {success: true, userId, storagePath};
});

exports.reviewIdentity = onCall(async (request) => {
  if (!request.auth?.token?.operator) {
    throw new HttpsError("permission-denied", "רק מפעיל מורשה יכול לאשר משתמשים.");
  }

  const userId = String(request.data?.userId || "").trim();
  const approved = request.data?.approved === true;

  if (!userId) {
    throw new HttpsError("invalid-argument", "חסר מזהה משתמש.");
  }

  const userDoc = await db.collection("users").doc(userId).get();
  if (!userDoc.exists) {
    throw new HttpsError("not-found", "משתמש לא נמצא.");
  }

  const userData = userDoc.data() || {};
  if (userData.identityVerificationStatus !== "pending") {
    throw new HttpsError("failed-precondition", "המשתמש לא ממתין לאישור.");
  }

  const storagePath = typeof userData.identityImageStoragePath === "string" ?
    userData.identityImageStoragePath.trim() : "";
  if (approved && !storagePath && !userData.identityImageURL && !userData.identityImageBase64) {
    throw new HttpsError("failed-precondition", "לא נמצא מסמך זהות לפני אישור.");
  }

  const status = approved ? "approved" : "rejected";
  const timestampField = approved ? "identityApprovedAt" : "identityRejectedAt";

  const reviewData = {
    identityVerificationStatus: status,
    canEnterApplication: approved,
    [timestampField]: admin.firestore.FieldValue.serverTimestamp(),
    identityReviewedAt: admin.firestore.FieldValue.serverTimestamp(),
    identityReviewedBy: request.auth.uid,
    identityImageBase64: admin.firestore.FieldValue.delete(),
    identityImageURL: admin.firestore.FieldValue.delete(),
    identityImageStoragePath: admin.firestore.FieldValue.delete(),
    identityImageContentType: admin.firestore.FieldValue.delete(),
  };

  const auditRef = db.collection("adminAuditLogs").doc();
  const batch = db.batch();
  batch.set(db.collection("users").doc(userId), reviewData, {merge: true});
  batch.set(auditRef, {
    action: approved ? "identity-approved" : "identity-rejected",
    targetUserId: userId,
    operatorUid: request.auth.uid,
    operatorEmail: request.auth.token.email || "",
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  await batch.commit();

  if (storagePath) {
    try {
      await admin.storage().bucket().file(storagePath).delete({ignoreNotFound: true});
    } catch (error) {
      logger.error("Identity image cleanup failed after review.", {userId, storagePath, error});
    }
  }

  return {userId, status};
});

exports.verifyAdminPin = onCall(async (request) => {
  throw new HttpsError("permission-denied", "כניסה באמצעות PIN בוטלה. יש להתחבר עם Google.");
});

exports.sendEmailAuthCode = onCall(async (request) => {
  const email = normalizeEmail(request.data?.email);
  if (!email || !email.includes("@")) {
    throw new HttpsError("invalid-argument", "כתובת אימייל לא תקינה.");
  }

  const emailKey = hashEmail(email);
  const code = String(crypto.randomInt(100000, 1000000));
  const codeHash = hashCode(code);
  const expiresAt = admin.firestore.Timestamp.fromDate(
    new Date(Date.now() + 10 * 60 * 1000),
  );

  await db.collection("emailAuthCodes").doc(emailKey).set({
    email,
    codeHash,
    expiresAt,
    attempts: 0,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  const delivery = await deliverEmailAuthCode(email, code);
  if (!delivery.sent) {
    await db.collection("emailAuthCodes").doc(emailKey).delete();
    throw new HttpsError(
      "failed-precondition",
      delivery.reason || "שליחת מייל לא הוגדרה בשרת.",
    );
  }

  logger.info("Email auth code sent.", {email, channel: delivery.channel});
  return {success: true, configured: true, channel: delivery.channel};
});

exports.verifyEmailAuthCode = onCall(async (request) => {
  const email = normalizeEmail(request.data?.email);
  const code = String(request.data?.code || "").trim();

  if (!email || !email.includes("@")) {
    throw new HttpsError("invalid-argument", "כתובת אימייל לא תקינה.");
  }
  if (!/^\d{6}$/.test(code)) {
    throw new HttpsError("invalid-argument", "קוד האימות חייב להיות 6 ספרות.");
  }

  const emailKey = hashEmail(email);
  const docRef = db.collection("emailAuthCodes").doc(emailKey);
  const snapshot = await docRef.get();
  if (!snapshot.exists) {
    throw new HttpsError("not-found", "לא נמצא קוד פעיל. שלח/י קוד מחדש.");
  }

  const data = snapshot.data() || {};
  const attempts = Number(data.attempts || 0);
  if (attempts >= 5) {
    await docRef.delete();
    throw new HttpsError("permission-denied", "יותר מדי ניסיונות. שלח/י קוד מחדש.");
  }

  const expiresAt = data.expiresAt?.toDate?.();
  if (!expiresAt || expiresAt.getTime() < Date.now()) {
    await docRef.delete();
    throw new HttpsError("deadline-exceeded", "פג תוקף הקוד. שלח/י קוד מחדש.");
  }

  if (hashCode(code) !== data.codeHash) {
    await docRef.set({attempts: attempts + 1}, {merge: true});
    logger.warn("Email auth code mismatch.", {email, attempts: attempts + 1});
    throw new HttpsError("permission-denied", "קוד האימות שגוי.");
  }

  const oneTimePassword = crypto.randomBytes(24).toString("base64url");

  try {
    let existingUser;
    try {
      existingUser = await admin.auth().getUserByEmail(email);
    } catch (lookupError) {
      if (lookupError.code !== "auth/user-not-found") {
        logger.error("getUserByEmail failed during email verify.", {email, lookupError});
        throw lookupError;
      }
      existingUser = null;
    }

    if (existingUser) {
      await admin.auth().updateUser(existingUser.uid, {
        emailVerified: true,
        password: oneTimePassword,
      });
    } else {
      await admin.auth().createUser({
        email,
        emailVerified: true,
        password: oneTimePassword,
      });
    }
  } catch (error) {
    logger.error("Failed to prepare Firebase Auth user after code verify.", {email, error});
    throw new HttpsError(
      "internal",
      "הקוד אומת, אבל הכניסה נכשלה בשרת. נסה/י «שלח קוד חדש».",
    );
  }

  await docRef.delete();

  return {success: true, email, oneTimePassword};
});

exports.authorizeWebOperator = onCall(async (request) => {
  if (!request.auth?.uid || !request.auth.token.email) {
    throw new HttpsError("unauthenticated", "יש להתחבר עם חשבון Google.");
  }

  if (request.auth.token.email_verified !== true) {
    throw new HttpsError("permission-denied", "כתובת Google אינה מאומתת.");
  }

  const email = normalizeEmail(request.auth.token.email);
  if (!loadOperatorEmails().has(email)) {
    logger.warn("Rejected web operator login.", {uid: request.auth.uid, email});
    throw new HttpsError("permission-denied", "החשבון אינו מורשה לניהול.");
  }

  const user = await admin.auth().getUser(request.auth.uid);
  await admin.auth().setCustomUserClaims(request.auth.uid, {
    ...(user.customClaims || {}),
    operator: true,
    adminPortal: true,
  });

  await db.collection("adminAuditLogs").add({
    action: "operator-login",
    operatorUid: request.auth.uid,
    operatorEmail: email,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  return {authorized: true};
});

exports.listPendingIdentityReviews = onCall(async (request) => {
  if (!request.auth?.token?.operator) {
    throw new HttpsError("permission-denied", "אין הרשאה.");
  }

  const snapshot = await db.collection("users")
    .where("identityVerificationStatus", "==", "pending")
    .get();

  const bucket = admin.storage().bucket();
  const reviews = [];

  for (const doc of snapshot.docs) {
    const data = doc.data();
    let imageURL = typeof data.identityImageURL === "string" ? data.identityImageURL : "";
    const storagePath = typeof data.identityImageStoragePath === "string" && data.identityImageStoragePath
      ? data.identityImageStoragePath
      : `identity/${doc.id}/document.jpg`;

    try {
      const file = bucket.file(storagePath);
      const [exists] = await file.exists();
      if (exists) {
        const [signedUrl] = await file.getSignedUrl({
          action: "read",
          expires: Date.now() + 5 * 60 * 1000,
        });
        imageURL = signedUrl;
      }
    } catch (error) {
      logger.warn("Could not create signed URL for identity image.", {userId: doc.id, error});
      imageURL = "";
    }

    reviews.push({
      userId: doc.id,
      firstName: data.firstName || "",
      lastName: data.lastName || "",
      phone: data.phone || "",
      email: data.email || "",
      lastKnownArea: data.lastKnownArea || "",
      identitySubmittedAt: data.identitySubmittedAt?.toDate?.()?.toISOString?.() || null,
      imageURL,
    });
  }

  reviews.sort((left, right) => {
    const leftTime = left.identitySubmittedAt ? Date.parse(left.identitySubmittedAt) : 0;
    const rightTime = right.identitySubmittedAt ? Date.parse(right.identitySubmittedAt) : 0;
    return leftTime - rightTime;
  });

  return {reviews};
});

function isValidOperator(email, phone) {
  const operatorEmails = loadOperatorEmails();
  const operatorPhones = loadOperatorPhones();
  if (operatorEmails.size === 0 && operatorPhones.size === 0) {
    return false;
  }

  const normalizedEmail = normalizeEmail(email);
  const normalizedPhone = normalizePhone(phone);

  return (normalizedEmail && operatorEmails.has(normalizedEmail)) ||
    (normalizedPhone && operatorPhones.has(normalizedPhone));
}

function normalizeEmail(email) {
  return String(email || "").trim().toLowerCase();
}

function normalizePhone(phone) {
  let digits = String(phone || "").replace(/\D/g, "");

  if (digits.startsWith("972")) {
    digits = `0${digits.slice(3)}`;
  }

  if (digits.startsWith("00972")) {
    digits = `0${digits.slice(5)}`;
  }

  return digits.slice(0, 10);
}

function normalizePhoneFromE164(e164Phone) {
  let digits = String(e164Phone || "").replace(/\D/g, "");
  if (digits.startsWith("972")) {
    digits = `0${digits.slice(3)}`;
  }
  return digits.slice(0, 10);
}

function chunk(items, size) {
  const chunks = [];
  for (let index = 0; index < items.length; index += size) {
    chunks.push(items.slice(index, index + size));
  }
  return chunks;
}

async function markPushResult(alertId, successCount, failureCount, status) {
  await db.collection("sosAlerts").doc(alertId).set({
    pushStatus: status,
    pushSentAt: admin.firestore.FieldValue.serverTimestamp(),
    pushSuccessCount: successCount,
    pushFailureCount: failureCount,
  }, {merge: true});
}

function hashEmail(email) {
  return crypto.createHash("sha256").update(normalizeEmail(email)).digest("hex");
}

function hashCode(code) {
  return crypto.createHash("sha256").update(String(code)).digest("hex");
}

async function deliverEmailAuthCode(email, code) {
  const subject = "קוד אימות ישראלה";
  const text = `קוד האימות שלך לישראלה: ${code}\n\n6 ספרות אקראיות — תקף 10 דקות.\nאם לא ביקשת קוד — התעלם/י מהודעה זו.`;
  const html = `
    <div dir="rtl" style="font-family:Arial,sans-serif;line-height:1.6">
      <h2>ישראלה — אימות מייל</h2>
      <p>קוד האימות שלך (6 ספרות):</p>
      <p style="font-size:32px;font-weight:bold;letter-spacing:6px">${code}</p>
      <p>הקוד אקראי ומאמת שהמייל שלך אמיתי. תקף 10 דקות.</p>
      <p style="color:#666">אם לא ביקשת קוד — התעלם/י מהודעה זו.</p>
    </div>
  `;

  const smtpHost = String(process.env.SMTP_HOST || "").trim();
  const smtpUser = String(process.env.SMTP_USER || "").trim();
  const smtpPass = String(process.env.SMTP_PASS || "").trim();
  const smtpFrom = String(process.env.SMTP_FROM || smtpUser || "").trim();

  if (smtpHost && smtpUser && smtpPass) {
    try {
      const nodemailer = require("nodemailer");
      const transporter = nodemailer.createTransport({
        host: smtpHost,
        port: Number(process.env.SMTP_PORT || 587),
        secure: String(process.env.SMTP_SECURE || "false") === "true",
        auth: {user: smtpUser, pass: smtpPass},
      });
      await transporter.sendMail({
        from: smtpFrom,
        to: email,
        subject,
        text,
        html,
      });
      return {sent: true, channel: "smtp"};
    } catch (error) {
      logger.error("SMTP email delivery failed.", {email, error});
      return {
        sent: false,
        reason: "שליחת המייל נכשלה (SMTP). בדוק/י הגדרות SMTP ב-Firebase Functions.",
      };
    }
  }

  return {
    sent: false,
    reason: "שליחת מייל לא הוגדרה. הגדר/י SMTP_HOST, SMTP_USER, SMTP_PASS ב-Firebase Functions.",
  };
}
