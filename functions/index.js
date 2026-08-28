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
            sound: "sos_double_beep.caf",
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

function isIncompleteRegistration(userData) {
  return userData?.canEnterApplication !== true;
}

function isCompleteRegisteredUser(userData) {
  return userData?.canEnterApplication === true;
}

async function collectUserIdsByContact(email, phone) {
  const ids = new Set();

  if (email) {
    for (const field of ["authEmailNormalized", "email", "loginEmail"]) {
      const snap = await db.collection("users").where(field, "==", email).get();
      snap.docs.forEach((doc) => ids.add(doc.id));
    }
  }

  if (phone) {
    for (const field of ["authPhoneNormalized", "phone", "loginPhone"]) {
      const snap = await db.collection("users").where(field, "==", phone).get();
      snap.docs.forEach((doc) => ids.add(doc.id));
    }
  }

  return ids;
}

async function authUserExists(uid) {
  try {
    await admin.auth().getUser(uid);
    return true;
  } catch (error) {
    if (error?.code === "auth/user-not-found") {
      return false;
    }
    throw error;
  }
}

async function purgeStaleRegistrationContacts(email, phone, excludeUserId = "") {
  const candidateIds = await collectUserIdsByContact(email, phone);

  for (const uid of candidateIds) {
    if (uid === excludeUserId) {
      continue;
    }

    const userDoc = await db.collection("users").doc(uid).get();
    const userData = userDoc.data() || {};
    const authExists = await authUserExists(uid);
    const incomplete = isIncompleteRegistration(userData);

    if (!authExists || incomplete) {
      await purgeUserAccount(uid);
      logger.info("Purged stale registration contact.", {
        uid,
        email,
        phone,
        authExists,
        incomplete,
      });
    }
  }

  if (email) {
    try {
      const authUser = await admin.auth().getUserByEmail(email);
      if (authUser.uid !== excludeUserId) {
        const userDoc = await db.collection("users").doc(authUser.uid).get();
        if (!userDoc.exists || isIncompleteRegistration(userDoc.data() || {})) {
          await purgeUserAccount(authUser.uid);
          logger.info("Purged orphan/incomplete email auth user.", {
            uid: authUser.uid,
            email,
          });
        }
      }
    } catch (error) {
      if (error?.code !== "auth/user-not-found") {
        throw error;
      }
    }
  }

  if (phone) {
    const e164Phone = toE164Phone(phone);
    if (e164Phone) {
      try {
        const authUser = await admin.auth().getUserByPhoneNumber(e164Phone);
        if (authUser.uid !== excludeUserId) {
          const userDoc = await db.collection("users").doc(authUser.uid).get();
          if (!userDoc.exists || isIncompleteRegistration(userDoc.data() || {})) {
            await purgeUserAccount(authUser.uid);
            logger.info("Purged orphan/incomplete phone auth user.", {
              uid: authUser.uid,
              phone,
            });
          }
        }
      } catch (error) {
        if (error?.code !== "auth/user-not-found") {
          throw error;
        }
      }
    }
  }
}

async function findRegistrationContactConflicts(email, phone, excludeUserId = "") {
  const conflicts = [];

  if (email) {
    for (const field of ["authEmailNormalized", "email", "loginEmail"]) {
      const snap = await db.collection("users").where(field, "==", email).limit(5).get();
      for (const doc of snap.docs) {
        if (doc.id === excludeUserId) {
          continue;
        }
        if (isCompleteRegisteredUser(doc.data() || {})) {
          conflicts.push("email");
          break;
        }
      }
      if (conflicts.includes("email")) {
        break;
      }
    }

    if (!conflicts.includes("email")) {
      try {
        const authUser = await admin.auth().getUserByEmail(email);
        if (authUser.uid !== excludeUserId) {
          const userDoc = await db.collection("users").doc(authUser.uid).get();
          if (userDoc.exists && isCompleteRegisteredUser(userDoc.data() || {})) {
            conflicts.push("email");
          } else {
            await purgeUserAccount(authUser.uid);
            logger.info("Removed orphan Firebase Auth user during availability check.", {
              uid: authUser.uid,
              email,
            });
          }
        }
      } catch (error) {
        if (error?.code !== "auth/user-not-found") {
          throw error;
        }
      }
    }
  }

  if (phone) {
    for (const field of ["authPhoneNormalized", "phone", "loginPhone"]) {
      const snap = await db.collection("users").where(field, "==", phone).limit(5).get();
      for (const doc of snap.docs) {
        if (doc.id === excludeUserId) {
          continue;
        }
        if (isCompleteRegisteredUser(doc.data() || {})) {
          conflicts.push("phone");
          break;
        }
      }
      if (conflicts.includes("phone")) {
        break;
      }
    }

    if (!conflicts.includes("phone")) {
      const e164Phone = toE164Phone(phone);
      if (e164Phone) {
        try {
          const authUser = await admin.auth().getUserByPhoneNumber(e164Phone);
          if (authUser.uid !== excludeUserId) {
            const userDoc = await db.collection("users").doc(authUser.uid).get();
            if (userDoc.exists && isCompleteRegisteredUser(userDoc.data() || {})) {
              conflicts.push("phone");
            } else {
              await purgeUserAccount(authUser.uid);
              logger.info("Removed orphan Firebase Auth user during availability check.", {
                uid: authUser.uid,
                phone,
              });
            }
          }
        } catch (error) {
          if (error?.code !== "auth/user-not-found") {
            throw error;
          }
        }
      }
    }
  }

  return conflicts;
}

exports.checkRegistrationAvailability = onCall(async (request) => {
  const email = normalizeEmail(request.data?.email);
  const phone = normalizePhone(request.data?.phone);
  const excludeUserId = String(request.data?.excludeUserId || "").trim();

  if (!email && !phone) {
    throw new HttpsError("invalid-argument", "חסר מייל או טלפון.");
  }

  await purgeStaleRegistrationContacts(email, phone, excludeUserId);
  const conflicts = await findRegistrationContactConflicts(email, phone, excludeUserId);

  if (conflicts.length > 0) {
    return {available: false, conflict: "user"};
  }

  return {available: true};
});

async function findRegisteredUserDocByEmail(email) {
  if (!email) {
    return null;
  }

  for (const field of ["authEmailNormalized", "email", "loginEmail"]) {
    const snap = await db.collection("users").where(field, "==", email).limit(5).get();
    for (const doc of snap.docs) {
      const data = doc.data() || {};
      if (data.canEnterApplication === true && isCompleteRegisteredUser(data)) {
        return doc;
      }
    }
  }

  return null;
}

async function findRegisteredUserDocByPhone(phone) {
  if (!phone) {
    return null;
  }

  for (const field of ["authPhoneNormalized", "phone", "loginPhone"]) {
    const snap = await db.collection("users").where(field, "==", phone).limit(5).get();
    for (const doc of snap.docs) {
      const data = doc.data() || {};
      if (data.canEnterApplication === true && isCompleteRegisteredUser(data)) {
        return doc;
      }
    }
  }

  return null;
}

function profileEmailFromData(data) {
  return normalizeEmail(data.email || data.loginEmail || data.authEmailNormalized || "");
}

function profilePhoneFromData(data) {
  return normalizePhone(data.phone || data.loginPhone || data.authPhoneNormalized || "");
}

exports.verifyLoginCredentials = onCall(async (request) => {
  const email = normalizeEmail(request.data?.email);
  const phone = normalizePhone(request.data?.phone);

  if (!email || !email.includes("@")) {
    throw new HttpsError("invalid-argument", "כתובת אימייל לא תקינה.");
  }
  if (!phone || !/^05\d{8}$/.test(phone)) {
    throw new HttpsError("invalid-argument", "מספר הטלפון לא תקין.");
  }

  const emailUser = await findRegisteredUserDocByEmail(email);
  const phoneUser = await findRegisteredUserDocByPhone(phone);

  if (!emailUser && !phoneUser) {
    const candidateIds = await collectUserIdsByContact(email, phone);
    for (const uid of candidateIds) {
      const userDoc = await db.collection("users").doc(uid).get();
      if (userDoc.exists && isIncompleteRegistration(userDoc.data() || {})) {
        throw new HttpsError(
          "failed-precondition",
          "ההרשמה לא הושלמה. חזור/י ל«הרשמה» והשלם/י אימות WhatsApp.",
        );
      }
    }

    throw new HttpsError(
      "not-found",
      "לא נמצא חשבון עם המייל ומספר הטלפון שהזנת. אם עדיין לא נרשמת, לחץ/י על «הרשמה».",
    );
  }

  if (emailUser && phoneUser && emailUser.id === phoneUser.id) {
    return {valid: true};
  }

  if (emailUser && !phoneUser) {
    const registeredPhone = profilePhoneFromData(emailUser.data() || {});
    if (registeredPhone && registeredPhone === phone) {
      return {valid: true};
    }
  }

  if (phoneUser && !emailUser) {
    const registeredEmail = profileEmailFromData(phoneUser.data() || {});
    if (registeredEmail && registeredEmail === email) {
      return {valid: true};
    }
  }

  throw new HttpsError(
    "failed-precondition",
    "קיים חשבון עם המייל או מספר הטלפון שהזנת, אך הפרטים לא תואמים לאותו משתמש. בדוק/י את הנתונים ונסה/י שוב.",
  );
});

exports.finalizeRegistration = onCall(async (request) => {
  if (!request.auth?.uid) {
    throw new HttpsError("unauthenticated", "יש להתחבר לפני השלמת הרשמה.");
  }

  const uid = request.auth.uid;
  const fullName = String(request.data?.fullName || "").trim();
  const nickname = String(request.data?.nickname || "").trim();
  const email = normalizeEmail(request.data?.email);
  const phone = normalizePhone(request.data?.phone);
  const lastKnownArea = String(request.data?.lastKnownArea || "לא ידוע").trim();
  const locationGroupKey = String(request.data?.locationGroupKey || "").trim();
  const lastAreaLatitude = request.data?.lastAreaLatitude;
  const lastAreaLongitude = request.data?.lastAreaLongitude;

  if (!fullName || !nickname || !email || !/^05\d{8}$/.test(phone)) {
    throw new HttpsError("invalid-argument", "פרטי הרשמה לא תקינים.");
  }

  if (request.data?.termsAccepted !== true) {
    throw new HttpsError(
      "failed-precondition",
      "יש לאשר את תנאי השימוש לפני סיום ההרשמה.",
    );
  }

  const authUser = await admin.auth().getUser(uid);
  if (!authUser.phoneNumber) {
    throw new HttpsError(
      "failed-precondition",
      "יש להשלים אימות WhatsApp לפני סיום ההרשמה.",
    );
  }

  const authPhone = normalizePhoneFromE164(authUser.phoneNumber);
  if (authPhone !== phone) {
    throw new HttpsError("permission-denied", "מספר הטלפון לא תואם לאימות WhatsApp.");
  }

  const authEmail = authUser.email ? normalizeEmail(authUser.email) : "";
  if (authEmail && authEmail !== email) {
    throw new HttpsError("permission-denied", "כתובת המייל לא תואמת לחשבון.");
  }

  if (!authUser.email || authEmail !== email) {
    try {
      await admin.auth().updateUser(uid, {email});
    } catch (error) {
      if (error?.code === "auth/email-already-exists") {
        throw new HttpsError("already-exists", "כתובת המייל כבר משויכת לחשבון אחר.");
      }
      throw error;
    }
  }

  const conflicts = await findRegistrationContactConflicts(email, phone, uid);
  if (conflicts.length > 0) {
    throw new HttpsError("already-exists", "קיים משתמש עם אותו מייל או טלפון.");
  }

  const existing = await db.collection("users").doc(uid).get();
  if (existing.exists && existing.data()?.canEnterApplication === true) {
    throw new HttpsError("already-exists", "קיים משתמש. השתמש/י בהתחברות.");
  }

  const nameParts = splitFullName(fullName);
  const userData = {
    userId: uid,
    fullName,
    firstName: nameParts.firstName,
    lastName: nameParts.lastName,
    displayTitle: fullName,
    nickname,
    phone,
    email,
    loginEmail: email,
    loginPhone: phone,
    authEmailNormalized: email,
    authPhoneNormalized: phone,
    authMethodsPrepared: ["phone"],
    emailVerified: false,
    phoneVerified: true,
    authProvider: "phone",
    lastKnownArea,
    locationGroupKey,
    locationPrecision: "cityOnly",
    identityVerificationStatus: "approved",
    canEnterApplication: true,
    termsAcceptedAt: admin.firestore.FieldValue.serverTimestamp(),
    identityApprovedAt: admin.firestore.FieldValue.serverTimestamp(),
    lastLocationUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
    ...(existing.exists ? {} : {createdAt: admin.firestore.FieldValue.serverTimestamp()}),
  };

  if (typeof lastAreaLatitude === "number" && typeof lastAreaLongitude === "number") {
    userData.lastAreaLatitude = lastAreaLatitude;
    userData.lastAreaLongitude = lastAreaLongitude;
  }

  await db.collection("users").doc(uid).set(userData, {merge: true});

  const presence = {
    userId: uid,
    lastKnownArea,
    locationGroupKey,
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  };
  if (typeof lastAreaLatitude === "number" && typeof lastAreaLongitude === "number") {
    presence.lastAreaLatitude = lastAreaLatitude;
    presence.lastAreaLongitude = lastAreaLongitude;
  }
  if (lastKnownArea && lastKnownArea !== "לא ידוע" && lastKnownArea !== "אזור נוכחי") {
    await db.collection("publicPresence").doc(uid).set(presence, {merge: true});
  }

  return {success: true, userId: uid};
});

exports.searchUserByPhone = onCall(async (request) => {
  const {uid: callerUid} = await resolveCallableAuthContext(request);
  await assertApprovedCallableUser(callerUid);

  const phone = normalizePhone(request.data?.phone);
  if (!phone || !/^05\d{8}$/.test(phone)) {
    throw new HttpsError("invalid-argument", "מספר טלפון לא תקין.");
  }

  const targetUid = await findUserIdByContact("", phone);
  if (!targetUid) {
    return {found: false};
  }

  if (targetUid === callerUid) {
    throw new HttpsError("invalid-argument", "אי אפשר לשלוח הצעה לעצמך.");
  }

  const userDoc = await db.collection("users").doc(targetUid).get();
  if (!userDoc.exists) {
    return {found: false};
  }

  const data = userDoc.data() || {};
  if (data.identityVerificationStatus !== "approved" || data.canEnterApplication !== true) {
    return {found: false, reason: "not_approved"};
  }

  return {
    found: true,
    userId: targetUid,
    fullName: String(data.fullName || data.displayTitle || "").trim(),
    nickname: String(data.nickname || "").trim(),
    phone: String(data.phone || data.loginPhone || phone).trim(),
  };
});

async function deleteDocumentsInQuery(query, batchSize = 200) {
  const snapshot = await query.limit(batchSize).get();
  if (snapshot.empty) {
    return 0;
  }

  const batch = db.batch();
  snapshot.docs.forEach((doc) => batch.delete(doc.ref));
  await batch.commit();
  return snapshot.size;
}

async function deleteUserChats(uid) {
  const chatsSnapshot = await db.collection("chats")
    .where("participants", "array-contains", uid)
    .get();

  for (const chatDoc of chatsSnapshot.docs) {
    let deletedCount = 0;
    do {
      deletedCount = await deleteDocumentsInQuery(
        chatDoc.ref.collection("messages"),
      );
    } while (deletedCount > 0);
    await chatDoc.ref.delete().catch(() => {});
  }
}

async function deleteReauthSessions(uid) {
  const sessionsSnapshot = await db.collection("profileContactReauthSessions")
    .where("uid", "==", uid)
    .get();

  for (const sessionDoc of sessionsSnapshot.docs) {
    await sessionDoc.ref.delete().catch(() => {});
  }
}

async function findUserIdByContact(email, phone) {
  const normalizedEmail = normalizeEmail(email);
  const normalizedPhone = normalizePhone(phone);

  if (normalizedPhone) {
    for (const field of ["phone", "loginPhone", "authPhoneNormalized"]) {
      const snap = await db.collection("users").where(field, "==", normalizedPhone).limit(1).get();
      if (!snap.empty) {
        return snap.docs[0].id;
      }
    }

    const e164Phone = toE164Phone(normalizedPhone);
    if (e164Phone) {
      try {
        const authUser = await admin.auth().getUserByPhoneNumber(e164Phone);
        return authUser.uid;
      } catch (error) {
        if (error?.code !== "auth/user-not-found") {
          throw error;
        }
      }
    }
  }

  if (normalizedEmail) {
    for (const field of ["email", "loginEmail", "authEmailNormalized"]) {
      const snap = await db.collection("users").where(field, "==", normalizedEmail).limit(1).get();
      if (!snap.empty) {
        return snap.docs[0].id;
      }
    }

    try {
      const authUser = await admin.auth().getUserByEmail(normalizedEmail);
      return authUser.uid;
    } catch (error) {
      if (error?.code !== "auth/user-not-found") {
        throw error;
      }
    }
  }

  return null;
}

async function purgeUserAccount(uid) {
  const userDoc = await db.collection("users").doc(uid).get();
  const userData = userDoc.data() || {};
  const deletedEmail = normalizeEmail(userData.email || userData.loginEmail || userData.authEmailNormalized);
  const deletedPhone = normalizePhone(userData.phone || userData.loginPhone || userData.authPhoneNormalized);

  const activeSosSnapshot = await db.collection("sosAlerts")
    .where("createdByUserId", "==", uid)
    .where("status", "==", "active")
    .get();

  for (const alertDoc of activeSosSnapshot.docs) {
    await alertDoc.ref.set({
      status: "cancelled",
      cancelledAt: admin.firestore.FieldValue.serverTimestamp(),
      cancelledReason: "account-deleted",
    }, {merge: true});
  }

  for (const field of ["fromUserId", "toUserId"]) {
    let deletedCount = 0;
    do {
      deletedCount = await deleteDocumentsInQuery(
        db.collection("friendRequests").where(field, "==", uid),
      );
    } while (deletedCount > 0);
  }

  await db.collection("publicPresence").doc(uid).delete().catch(() => {});

  let deletedCount = 0;
  do {
    deletedCount = await deleteDocumentsInQuery(
      db.collection("users").doc(uid).collection("movementHistory"),
    );
  } while (deletedCount > 0);

  await db.collection("identityUploads").doc(uid).delete().catch(() => {});
  await db.collection("profileContactReauth").doc(uid).delete().catch(() => {});
  await db.collection("profileContactChange").doc(uid).delete().catch(() => {});
  await deleteReauthSessions(uid);
  await deleteUserChats(uid);

  try {
    const bucket = admin.storage().bucket();
    await bucket.file(`identity/${uid}/document.jpg`).delete({ignoreNotFound: true});
    await bucket.file(`profiles/${uid}/avatar.jpg`).delete({ignoreNotFound: true});
  } catch (error) {
    logger.warn("Could not delete identity storage file during account deletion.", {uid, error});
  }

  await db.collection("users").doc(uid).delete().catch(() => {});

  if (deletedEmail) {
    await db.collection("emailAuthCodes").doc(hashEmail(deletedEmail)).delete().catch(() => {});
  }
  if (deletedPhone) {
    await db.collection("phoneAuthCodes").doc(hashPhone(deletedPhone)).delete().catch(() => {});
  }

  try {
    await admin.auth().deleteUser(uid);
  } catch (error) {
    if (error?.code !== "auth/user-not-found") {
      logger.error("Failed to delete Firebase Auth user.", {uid, error});
      throw new HttpsError("internal", "לא הצלחנו למחוק את החשבון. נסה/י שוב.");
    }
  }

  return {uid, deletedEmail, deletedPhone};
}

exports.deleteUserAccount = onCall(async (request) => {
  const {uid} = await resolveCallableAuthContext(request);
  const result = await purgeUserAccount(uid);
  logger.info("User account deleted.", {uid: result.uid});
  return {success: true, ...result};
});

exports.adminDeleteUserByContact = onCall(async (request) => {
  const username = String(request.data?.username || "").trim();
  const password = String(request.data?.password || "");
  const email = normalizeEmail(request.data?.email);
  const phone = normalizePhone(request.data?.phone);

  if (!username || !password) {
    throw new HttpsError("invalid-argument", "יש להזין שם משתמש וסיסמה של מפעיל.");
  }
  if (!email && !phone) {
    throw new HttpsError("invalid-argument", "יש להזין מייל או טלפון.");
  }

  const expectedUsername = String(process.env.ADMIN_PORTAL_USERNAME || "").trim();
  const expectedPassword = String(process.env.ADMIN_PORTAL_PASSWORD || "");
  if (!expectedUsername || !expectedPassword) {
    throw new HttpsError("failed-precondition", "פורטל המפעיל לא מוגדר בשרת.");
  }

  await assertAdminLoginAllowed(username);

  const usernameOk = timingSafeEqualString(username, expectedUsername);
  const passwordOk = timingSafeEqualString(password, expectedPassword);
  if (!usernameOk || !passwordOk) {
    await recordAdminLoginFailure(username);
    throw new HttpsError("permission-denied", "שם משתמש או סיסמה שגויים.");
  }

  await clearAdminLoginFailures(username);

  const uid = await findUserIdByContact(email, phone);
  if (!uid) {
    return {success: true, status: "USER_NOT_FOUND"};
  }

  const result = await purgeUserAccount(uid);

  await db.collection("adminAuditLogs").add({
    action: "admin-delete-user",
    targetUid: uid,
    targetEmail: result.deletedEmail || email,
    targetPhone: result.deletedPhone || phone,
    operatorUsername: expectedUsername,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  logger.info("Admin deleted user account.", {uid, email, phone});
  return {success: true, status: "DELETED", ...result};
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


exports.verifyAdminPin = onCall(async (request) => {
  throw new HttpsError("permission-denied", "כניסה באמצעות PIN בוטלה. השתמש/י בשם משתמש וסיסמה.");
});

exports.loginAdminPortal = onCall(async (request) => {
  const username = String(request.data?.username || "").trim();
  const password = String(request.data?.password || "");

  if (!username || !password) {
    throw new HttpsError("invalid-argument", "יש להזין שם משתמש וסיסמה.");
  }

  const expectedUsername = String(process.env.ADMIN_PORTAL_USERNAME || "").trim();
  const expectedPassword = String(process.env.ADMIN_PORTAL_PASSWORD || "");
  if (!expectedUsername || !expectedPassword) {
    logger.error("ADMIN_PORTAL_USERNAME/PASSWORD missing in environment.");
    throw new HttpsError(
      "failed-precondition",
      "פורטל המפעיל לא מוגדר בשרת. הוסף ADMIN_PORTAL_USERNAME/PASSWORD ופרוס functions.",
    );
  }

  await assertAdminLoginAllowed(username);

  const usernameOk = timingSafeEqualString(username, expectedUsername);
  const passwordOk = timingSafeEqualString(password, expectedPassword);
  if (!usernameOk || !passwordOk) {
    await recordAdminLoginFailure(username);
    throw new HttpsError("permission-denied", "שם משתמש או סיסמה שגויים.");
  }

  await clearAdminLoginFailures(username);

  const uid = ADMIN_PORTAL_UID;
  await ensureAdminPortalAuthUser(uid, expectedUsername);
  await admin.auth().setCustomUserClaims(uid, {
    operator: true,
    adminPortal: true,
  });

  const customToken = await admin.auth().createCustomToken(uid, {
    operator: true,
    adminPortal: true,
  });

  await db.collection("adminAuditLogs").add({
    action: "operator-password-login",
    operatorUid: uid,
    operatorUsername: expectedUsername,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  return {customToken};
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

  const verifyOnly = request.data?.verifyOnly === true;
  const finalizeProfileContact = request.data?.finalizeProfileContact === true;
  if (verifyOnly || finalizeProfileContact) {
    const {uid} = await resolveCallableAuthContext(request);
    const profile = (await db.collection("users").doc(uid).get()).data() || {};

    if (finalizeProfileContact) {
      const reauthToken = String(request.data?.reauthToken || "").trim();
      const sessionRef = await assertValidReauthSession(reauthToken, uid);
      const field = String(request.data?.field || "email").trim();
      if (field !== "email") {
        throw new HttpsError("invalid-argument", "שדה לא תקין.");
      }
      await applyProfileContactUpdate(uid, field, email, profile);
      await sessionRef.delete();
      await docRef.delete();
      return {success: true, field, value: email};
    }

    if (request.data?.issueReauthToken === true) {
      const expectedEmail = pickProfileEmail(profile);
      if (!expectedEmail || normalizeEmail(email) !== expectedEmail) {
        throw new HttpsError("permission-denied", "המייל לא תואם לפרופיל.");
      }
      const reauthToken = crypto.randomUUID();
      await db.collection("profileContactReauthSessions").doc(reauthToken).set({
        uid,
        channel: "email",
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        expiresAt: admin.firestore.Timestamp.fromDate(new Date(Date.now() + 15 * 60 * 1000)),
      });
      await docRef.delete();
      return {success: true, reauthToken};
    }

    await docRef.delete();
    return {success: true};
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

exports.sendPhoneAuthCode = onCall(async (request) => {
  const phone = normalizePhone(request.data?.phone);
  if (!phone || !/^05\d{8}$/.test(phone)) {
    throw new HttpsError("invalid-argument", "מספר הטלפון לא תקין.");
  }

  const channel = String(request.data?.channel || "sms").trim().toLowerCase();
  const phoneKey = hashPhone(phone);
  const code = String(crypto.randomInt(100000, 1000000));
  const codeHash = hashCode(code);
  const expiresAt = admin.firestore.Timestamp.fromDate(
    new Date(Date.now() + 10 * 60 * 1000),
  );

  await db.collection("phoneAuthCodes").doc(phoneKey).set({
    phone,
    e164Phone: toE164Phone(phone),
    codeHash,
    expiresAt,
    attempts: 0,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  const delivery = channel === "whatsapp" ?
    await deliverPhoneAuthCodeViaWhatsApp(phone, code) :
    await deliverPhoneAuthCode(phone, code);
  if (!delivery.sent) {
    await db.collection("phoneAuthCodes").doc(phoneKey).delete();
    throw new HttpsError(
      "failed-precondition",
      delivery.reason || "שליחת קוד לא הוגדרה בשרת.",
    );
  }

  logger.info("Phone auth code sent.", {phone, channel: delivery.channel});
  return {success: true, configured: true, channel: delivery.channel};
});

exports.verifyPhoneAuthCode = onCall(async (request) => {
  const phone = normalizePhone(request.data?.phone);
  const code = String(request.data?.code || "").trim();

  if (!phone || !/^05\d{8}$/.test(phone)) {
    throw new HttpsError("invalid-argument", "מספר הטלפון לא תקין.");
  }
  if (!/^\d{6}$/.test(code)) {
    throw new HttpsError("invalid-argument", "קוד האימות חייב להיות 6 ספרות.");
  }

  const phoneKey = hashPhone(phone);
  const docRef = db.collection("phoneAuthCodes").doc(phoneKey);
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
    logger.warn("Phone auth code mismatch.", {phone, attempts: attempts + 1});
    throw new HttpsError("permission-denied", "קוד האימות שגוי.");
  }

  const verifyOnly = request.data?.verifyOnly === true;
  const finalizeProfileContact = request.data?.finalizeProfileContact === true;
  const linkToExistingUser = request.data?.linkToExistingUser === true;
  if (verifyOnly || finalizeProfileContact) {
    const {uid} = await resolveCallableAuthContext(request);
    const profile = (await db.collection("users").doc(uid).get()).data() || {};

    if (finalizeProfileContact) {
      const reauthToken = String(request.data?.reauthToken || "").trim();
      const sessionRef = await assertValidReauthSession(reauthToken, uid);
      const field = String(request.data?.field || "phone").trim();
      if (field !== "phone") {
        throw new HttpsError("invalid-argument", "שדה לא תקין.");
      }
      await applyProfileContactUpdate(uid, field, phone, profile);
      await sessionRef.delete();
      await docRef.delete();
      return {success: true, field, value: phone};
    }

    if (request.data?.issueReauthToken === true) {
      const expectedPhone = pickProfilePhone(profile);
      if (!expectedPhone || normalizePhone(phone) !== expectedPhone) {
        throw new HttpsError("permission-denied", "הטלפון לא תואם לפרופיל.");
      }
      const reauthToken = crypto.randomUUID();
      await db.collection("profileContactReauthSessions").doc(reauthToken).set({
        uid,
        channel: "phone",
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        expiresAt: admin.firestore.Timestamp.fromDate(new Date(Date.now() + 15 * 60 * 1000)),
      });
      await docRef.delete();
      return {success: true, reauthToken};
    }

    await docRef.delete();
    return {success: true};
  }

  if (linkToExistingUser) {
    const {uid} = await resolveCallableAuthContext(request);
    const e164Phone = toE164Phone(phone);

    try {
      const existingPhoneUser = await admin.auth().getUserByPhoneNumber(e164Phone);
      if (existingPhoneUser.uid !== uid) {
        throw new HttpsError("already-exists", "מספר הטלפון כבר משויך לחשבון אחר.");
      }
    } catch (error) {
      if (error instanceof HttpsError) {
        throw error;
      }
      if (error?.code !== "auth/user-not-found") {
        throw error;
      }
    }

    await admin.auth().updateUser(uid, {phoneNumber: e164Phone});
    await docRef.delete();
    return {success: true, phone, e164Phone, linked: true};
  }

  const e164Phone = toE164Phone(phone);

  try {
    const user = await getOrCreatePhoneAuthUser(e164Phone, phone);
    const customToken = await admin.auth().createCustomToken(user.uid, {
      phoneVerified: true,
      authProvider: "phone",
    });
    await docRef.delete();
    return {success: true, phone, e164Phone, customToken};
  } catch (error) {
    logger.error("Failed to prepare Firebase Auth user after phone verify.", {phone, error});
    throw new HttpsError(
      "internal",
      "הקוד אומת, אבל הכניסה נכשלה בשרת. נסה/י «שלח קוד מחדש».",
    );
  }
});

async function resolveCallableAuthContext(request) {
  if (request.auth?.uid) {
    return {uid: request.auth.uid};
  }

  const explicitToken = String(request.data?.idToken || "").trim();
  if (!explicitToken) {
    throw new HttpsError("unauthenticated", "יש להתחבר לפני שינוי פרטים.");
  }

  try {
    const decoded = await admin.auth().verifyIdToken(explicitToken);
    if (!decoded.uid) {
      throw new HttpsError("unauthenticated", "יש להתחבר לפני שינוי פרטים.");
    }
    return {uid: decoded.uid};
  } catch (error) {
    logger.warn("Callable idToken verification failed.", {error});
    throw new HttpsError("unauthenticated", "יש להתחבר לפני שינוי פרטים.");
  }
}

async function assertApprovedCallableUser(uid) {
  const userDoc = await db.collection("users").doc(uid).get();
  if (!userDoc.exists) {
    throw new HttpsError("permission-denied", "לא נמצא פרופיל משתמש.");
  }

  const data = userDoc.data() || {};
  if (data.identityVerificationStatus !== "approved" || data.canEnterApplication !== true) {
    throw new HttpsError("permission-denied", "החשבון טרם אושר.");
  }
}

function pickProfileEmail(data) {
  return normalizeEmail(data.authEmailNormalized || data.email || data.loginEmail || "");
}

function pickProfilePhone(data) {
  return normalizePhone(data.authPhoneNormalized || data.phone || data.loginPhone || "");
}

async function applyProfileContactUpdate(uid, field, newValue, profile) {
  const currentEmail = pickProfileEmail(profile || {});
  const currentPhone = pickProfilePhone(profile || {});

  if (field === "email") {
    const normalized = normalizeEmail(newValue);
    if (!normalized || !normalized.includes("@")) {
      throw new HttpsError("invalid-argument", "כתובת אימייל לא תקינה.");
    }
    if (normalized === currentEmail) {
      throw new HttpsError("invalid-argument", "זה כבר המייל שלך.");
    }
    const conflicts = await findRegistrationContactConflicts(normalized, "", uid);
    if (conflicts.length > 0) {
      throw new HttpsError("already-exists", "הפרט כבר בשימוש בחשבון אחר.");
    }
    try {
      await admin.auth().updateUser(uid, {
        email: normalized,
        emailVerified: true,
      });
    } catch (error) {
      logger.error("Failed to update Firebase Auth email.", {uid, error});
      throw new HttpsError("internal", "לא הצלחנו לעדכן את המייל. נסה/י שוב.");
    }
    await db.collection("users").doc(uid).set({
      email: normalized,
      loginEmail: normalized,
      authEmailNormalized: normalized,
      emailVerified: true,
      contactUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, {merge: true});
    return;
  }

  if (field === "phone") {
    const normalized = normalizePhone(newValue);
    if (!normalized || !/^05\d{8}$/.test(normalized)) {
      throw new HttpsError("invalid-argument", "מספר הטלפון לא תקין.");
    }
    if (normalized === currentPhone) {
      throw new HttpsError("invalid-argument", "זה כבר הטלפון שלך.");
    }
    const conflicts = await findRegistrationContactConflicts("", normalized, uid);
    if (conflicts.length > 0) {
      throw new HttpsError("already-exists", "הפרט כבר בשימוש בחשבון אחר.");
    }
    try {
      await admin.auth().updateUser(uid, {
        phoneNumber: toE164Phone(normalized),
      });
    } catch (error) {
      logger.error("Failed to update Firebase Auth phone.", {uid, error});
      throw new HttpsError("internal", "לא הצלחנו לעדכן את הטלפון. נסה/י שוב.");
    }
    await db.collection("users").doc(uid).set({
      phone: normalized,
      loginPhone: normalized,
      authPhoneNormalized: normalized,
      phoneVerified: true,
      contactUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, {merge: true});
    return;
  }

  throw new HttpsError("invalid-argument", "שדה לא תקין.");
}

async function assertValidReauthSession(reauthToken, uid) {
  const token = String(reauthToken || "").trim();
  if (!token) {
    throw new HttpsError("failed-precondition", "נדרש אימות מחדש. התחל/י מהתחלה.");
  }

  const sessionRef = db.collection("profileContactReauthSessions").doc(token);
  const snapshot = await sessionRef.get();
  if (!snapshot.exists) {
    throw new HttpsError("failed-precondition", "פג תוקף האימות. התחל/י מהתחלה.");
  }

  const data = snapshot.data() || {};
  if (String(data.uid || "") !== uid) {
    throw new HttpsError("permission-denied", "אימות לא תואם למשתמש.");
  }

  const expiresAt = data.expiresAt?.toDate?.();
  if (!expiresAt || expiresAt.getTime() < Date.now()) {
    await sessionRef.delete();
    throw new HttpsError("deadline-exceeded", "פג תוקף האימות. התחל/י מהתחלה.");
  }

  return sessionRef;
}

async function verifyStoredChallengeCode(docRef, code) {
  const trimmedCode = String(code || "").trim();
  if (!/^\d{6}$/.test(trimmedCode)) {
    throw new HttpsError("invalid-argument", "קוד האימות חייב להיות 6 ספרות.");
  }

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

  if (hashCode(trimmedCode) !== data.codeHash) {
    await docRef.set({attempts: attempts + 1}, {merge: true});
    throw new HttpsError("permission-denied", "קוד האימות שגוי.");
  }

  return data;
}

exports.sendProfileReauthCode = onCall(async (request) => {
  const uid = String(request.auth?.uid || "");
  if (!uid) {
    throw new HttpsError("unauthenticated", "יש להתחבר לפני שינוי פרטים.");
  }

  const channel = String(request.data?.channel || "").trim();
  if (channel !== "email" && channel !== "phone") {
    throw new HttpsError("invalid-argument", "ערוץ אימות לא תקין.");
  }

  const profile = (await db.collection("users").doc(uid).get()).data() || {};
  const code = String(crypto.randomInt(100000, 1000000));
  const expiresAt = admin.firestore.Timestamp.fromDate(new Date(Date.now() + 10 * 60 * 1000));

  let destination = "";
  let delivery;

  if (channel === "email") {
    destination = pickProfileEmail(profile);
    if (!destination) {
      throw new HttpsError("failed-precondition", "לא נמצא מייל בפרופיל.");
    }
    delivery = await deliverEmailAuthCode(destination, code);
  } else {
    destination = pickProfilePhone(profile);
    if (!destination) {
      throw new HttpsError("failed-precondition", "לא נמצא טלפון בפרופיל.");
    }
    delivery = await deliverPhoneAuthCode(destination, code);
  }

  if (!delivery.sent) {
    throw new HttpsError(
      "failed-precondition",
      delivery.reason || "לא הצלחנו לשלוח קוד אימות.",
    );
  }

  await db.collection("profileContactReauth").doc(uid).set({
    channel,
    destination,
    codeHash: hashCode(code),
    expiresAt,
    attempts: 0,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  return {success: true, channel, destinationMasked: maskContactDestination(channel, destination)};
});

exports.verifyProfileReauthCode = onCall(async (request) => {
  const uid = String(request.auth?.uid || "");
  if (!uid) {
    throw new HttpsError("unauthenticated", "יש להתחבר לפני שינוי פרטים.");
  }

  const docRef = db.collection("profileContactReauth").doc(uid);
  await verifyStoredChallengeCode(docRef, request.data?.code);

  const reauthToken = crypto.randomUUID();
  await db.collection("profileContactReauthSessions").doc(reauthToken).set({
    uid,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
    expiresAt: admin.firestore.Timestamp.fromDate(new Date(Date.now() + 15 * 60 * 1000)),
  });
  await docRef.delete();

  return {success: true, reauthToken};
});

exports.sendProfileNewContactCode = onCall(async (request) => {
  const uid = String(request.auth?.uid || "");
  if (!uid) {
    throw new HttpsError("unauthenticated", "יש להתחבר לפני שינוי פרטים.");
  }

  await assertValidReauthSession(request.data?.reauthToken, uid);

  const field = String(request.data?.field || "").trim();
  if (field !== "email" && field !== "phone") {
    throw new HttpsError("invalid-argument", "שדה לא תקין.");
  }

  const profile = (await db.collection("users").doc(uid).get()).data() || {};
  const newValue = field === "email"
    ? normalizeEmail(request.data?.newValue)
    : normalizePhone(request.data?.newValue);

  if (field === "email" && (!newValue || !newValue.includes("@"))) {
    throw new HttpsError("invalid-argument", "כתובת אימייל לא תקינה.");
  }
  if (field === "phone" && (!newValue || !/^05\d{8}$/.test(newValue))) {
    throw new HttpsError("invalid-argument", "מספר הטלפון לא תקין.");
  }

  const currentEmail = pickProfileEmail(profile);
  const currentPhone = pickProfilePhone(profile);
  if (field === "email" && newValue === currentEmail) {
    throw new HttpsError("invalid-argument", "זה כבר המייל שלך.");
  }
  if (field === "phone" && newValue === currentPhone) {
    throw new HttpsError("invalid-argument", "זה כבר הטלפון שלך.");
  }

  const conflicts = await findRegistrationContactConflicts(
    field === "email" ? newValue : "",
    field === "phone" ? newValue : "",
    uid,
  );
  if (conflicts.length > 0) {
    throw new HttpsError("already-exists", "הפרט כבר בשימוש בחשבון אחר.");
  }

  const code = String(crypto.randomInt(100000, 1000000));
  const expiresAt = admin.firestore.Timestamp.fromDate(new Date(Date.now() + 10 * 60 * 1000));
  let delivery;

  if (field === "email") {
    delivery = await deliverEmailAuthCode(newValue, code);
  } else {
    delivery = await deliverPhoneAuthCode(newValue, code);
  }

  if (!delivery.sent) {
    throw new HttpsError(
      "failed-precondition",
      delivery.reason || "לא הצלחנו לשלוח קוד אימות.",
    );
  }

  await db.collection("profileContactChange").doc(uid).set({
    field,
    newValue,
    codeHash: hashCode(code),
    expiresAt,
    attempts: 0,
    reauthToken: String(request.data?.reauthToken || ""),
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  return {success: true, field, destinationMasked: maskContactDestination(field, newValue)};
});

exports.updateProfileContact = onCall(async (request) => {
  const uid = String(request.auth?.uid || "");
  if (!uid) {
    throw new HttpsError("unauthenticated", "יש להתחבר לפני שינוי פרטים.");
  }

  const reauthToken = String(request.data?.reauthToken || "").trim();
  const sessionRef = await assertValidReauthSession(reauthToken, uid);

  const changeRef = db.collection("profileContactChange").doc(uid);
  const changeData = await verifyStoredChallengeCode(changeRef, request.data?.code);

  const field = String(changeData.field || request.data?.field || "").trim();
  const newValue = field === "email"
    ? normalizeEmail(changeData.newValue || request.data?.newValue)
    : normalizePhone(changeData.newValue || request.data?.newValue);

  if (String(changeData.reauthToken || "") !== reauthToken) {
    throw new HttpsError("permission-denied", "אימות לא תואם. התחל/י מהתחלה.");
  }

  const profile = (await db.collection("users").doc(uid).get()).data() || {};
  const currentEmail = pickProfileEmail(profile);
  const currentPhone = pickProfilePhone(profile);
  const conflicts = await findRegistrationContactConflicts(
    field === "email" ? newValue : currentEmail,
    field === "phone" ? newValue : currentPhone,
    uid,
  );
  if (conflicts.length > 0) {
    throw new HttpsError("already-exists", "הפרט כבר בשימוש בחשבון אחר.");
  }

  const authUpdate = {};
  const firestoreUpdate = {
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  };

  if (field === "email") {
    authUpdate.email = newValue;
    authUpdate.emailVerified = true;
    firestoreUpdate.email = newValue;
    firestoreUpdate.loginEmail = newValue;
    firestoreUpdate.authEmailNormalized = newValue;
    firestoreUpdate.emailVerified = true;
  } else if (field === "phone") {
    authUpdate.phoneNumber = toE164Phone(newValue);
    firestoreUpdate.phone = newValue;
    firestoreUpdate.loginPhone = newValue;
    firestoreUpdate.authPhoneNormalized = newValue;
    firestoreUpdate.phoneVerified = true;
  } else {
    throw new HttpsError("invalid-argument", "שדה לא תקין.");
  }

  try {
    await admin.auth().updateUser(uid, authUpdate);
  } catch (error) {
    logger.error("Failed to update Firebase Auth contact.", {uid, field, error});
    throw new HttpsError("internal", "לא הצלחנו לעדכן את החשבון. נסה/י שוב.");
  }

  await db.collection("users").doc(uid).set(firestoreUpdate, {merge: true});
  await changeRef.delete();
  await sessionRef.delete();

  return {success: true, field, value: newValue};
});

function maskContactDestination(channel, value) {
  const trimmed = String(value || "").trim();
  if (!trimmed) {
    return "";
  }
  if (channel === "email") {
    const [local, domain] = trimmed.split("@");
    if (!local || !domain) {
      return trimmed;
    }
    const visible = local.slice(0, Math.min(2, local.length));
    return `${visible}***@${domain}`;
  }
  if (trimmed.length <= 4) {
    return trimmed;
  }
  return `${trimmed.slice(0, 3)}***${trimmed.slice(-2)}`;
}

exports.authorizeWebOperator = onCall(async (request) => {
  if (!request.auth?.uid || !request.auth.token.email) {
    throw new HttpsError("unauthenticated", "יש להתחבר עם חשבון Google.");
  }

  if (request.auth.token.email_verified !== true) {
    throw new HttpsError("permission-denied", "כתובת Google אינה מאומתת.");
  }

  const allowedEmails = loadOperatorEmails();
  if (allowedEmails.size === 0) {
    logger.error("OPERATOR_EMAILS is empty — no web operators can sign in.");
    throw new HttpsError(
      "failed-precondition",
      "שרת המפעילים לא מוגדר (OPERATOR_EMAILS). פרוס/י functions מחדש.",
    );
  }

  const email = normalizeEmail(request.auth.token.email);
  if (!allowedEmails.has(email)) {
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

function normalizePhoneFromE164(e164Phone) {
  let digits = String(e164Phone || "").replace(/\D/g, "");
  if (digits.startsWith("972")) {
    digits = `0${digits.slice(3)}`;
  }
  return digits;
}

function splitFullName(fullName) {
  const parts = String(fullName || "").trim().split(/\s+/).filter(Boolean);
  if (parts.length === 0) {
    return {firstName: "משתמש", lastName: ""};
  }
  if (parts.length === 1) {
    return {firstName: parts[0], lastName: ""};
  }
  return {firstName: parts[0], lastName: parts.slice(1).join(" ")};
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

const ADMIN_PORTAL_UID = "admin-portal-operator";
const ADMIN_LOGIN_MAX_ATTEMPTS = 5;
const ADMIN_LOGIN_LOCK_MINUTES = 15;

function timingSafeEqualString(left, right) {
  const leftBuffer = Buffer.from(String(left));
  const rightBuffer = Buffer.from(String(right));
  if (leftBuffer.length !== rightBuffer.length) {
    return false;
  }
  return crypto.timingSafeEqual(leftBuffer, rightBuffer);
}

function adminLoginAttemptKey(username) {
  return crypto.createHash("sha256").update(String(username).trim().toLowerCase()).digest("hex");
}

async function assertAdminLoginAllowed(username) {
  const doc = await db.collection("adminLoginAttempts").doc(adminLoginAttemptKey(username)).get();
  if (!doc.exists) {
    return;
  }

  const data = doc.data() || {};
  const attempts = Number(data.attempts || 0);
  const lockedUntil = data.lockedUntil?.toDate?.();
  if (lockedUntil && lockedUntil.getTime() > Date.now()) {
    throw new HttpsError("resource-exhausted", "יותר מדי ניסיונות. נסה/י שוב בעוד כמה דקות.");
  }

  if (attempts >= ADMIN_LOGIN_MAX_ATTEMPTS && lockedUntil && lockedUntil.getTime() <= Date.now()) {
    await doc.ref.delete();
  }
}

async function recordAdminLoginFailure(username) {
  const ref = db.collection("adminLoginAttempts").doc(adminLoginAttemptKey(username));
  const doc = await ref.get();
  const attempts = Number(doc.data()?.attempts || 0) + 1;
  const payload = {
    attempts,
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  };

  if (attempts >= ADMIN_LOGIN_MAX_ATTEMPTS) {
    payload.lockedUntil = admin.firestore.Timestamp.fromDate(
      new Date(Date.now() + ADMIN_LOGIN_LOCK_MINUTES * 60 * 1000),
    );
  }

  await ref.set(payload, {merge: true});
}

async function clearAdminLoginFailures(username) {
  await db.collection("adminLoginAttempts").doc(adminLoginAttemptKey(username)).delete();
}

async function ensureAdminPortalAuthUser(uid, username) {
  const email = `${normalizeEmail(username).replace(/[^a-z0-9._-]/g, "") || "admin"}@admin.israela.local`;

  try {
    await admin.auth().getUser(uid);
  } catch (error) {
    if (error?.code !== "auth/user-not-found") {
      throw error;
    }

    await admin.auth().createUser({
      uid,
      email,
      emailVerified: true,
      disabled: false,
    });
  }
}

function hashEmail(email) {
  return crypto.createHash("sha256").update(normalizeEmail(email)).digest("hex");
}

function hashPhone(phone) {
  return crypto.createHash("sha256").update(normalizePhone(phone)).digest("hex");
}

function hashCode(code) {
  return crypto.createHash("sha256").update(String(code)).digest("hex");
}

function toE164Phone(phone) {
  const normalized = normalizePhone(phone);
  if (!normalized) {
    return "";
  }
  return `+972${normalized.slice(1)}`;
}

function escapeXml(value) {
  return String(value || "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&apos;");
}

function parseInforuResponse(xmlText) {
  const statusMatch = String(xmlText || "").match(/<Status>\s*(-?\d+)\s*<\/Status>/i);
  const descriptionMatch = String(xmlText || "").match(/<Description>\s*([^<]+)\s*<\/Description>/i);
  return {
    status: statusMatch ? Number(statusMatch[1]) : -1,
    description: descriptionMatch?.[1]?.trim() || "",
  };
}

async function deliverPhoneAuthCodeViaWhatsApp(normalizedPhone, code) {
  const phoneNumberId = String(process.env.WHATSAPP_PHONE_NUMBER_ID || "").trim();
  const accessToken = String(process.env.WHATSAPP_ACCESS_TOKEN || "").trim();
  const templateName = String(process.env.WHATSAPP_OTP_TEMPLATE || "israela_verification").trim();
  const templateLanguage = String(process.env.WHATSAPP_OTP_TEMPLATE_LANG || "he").trim();
  const buttonMode = String(process.env.WHATSAPP_OTP_TEMPLATE_BUTTON || "copy_code").trim().toLowerCase();

  if (!phoneNumberId || !accessToken) {
    return {sent: false, reason: "שליחת WhatsApp לא הוגדרה בשרת."};
  }

  const to = toE164Phone(normalizedPhone).replace("+", "");
  const components = [
    {
      type: "body",
      parameters: [{type: "text", text: code}],
    },
  ];

  if (buttonMode === "copy_code") {
    components.push({
      type: "button",
      sub_type: "url",
      index: "0",
      parameters: [{type: "text", text: code}],
    });
  }

  try {
    const response = await fetch(`https://graph.facebook.com/v21.0/${phoneNumberId}/messages`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        messaging_product: "whatsapp",
        to,
        type: "template",
        template: {
          name: templateName,
          language: {code: templateLanguage},
          components,
        },
      }),
    });

    const payload = await response.json();
    if (response.ok && payload?.messages?.length) {
      return {sent: true, channel: "whatsapp"};
    }

    logger.error("WhatsApp OTP send failed.", {
      phone: normalizedPhone,
      status: response.status,
      payload,
    });

    const apiMessage = String(payload?.error?.message || "").trim();
    let reason = apiMessage || "שליחת WhatsApp נכשלה.";
    const lower = reason.toLowerCase();
    if (lower.includes("template") || lower.includes("does not exist")) {
      reason = "תבנית WhatsApp לא קיימת או לא מאושרת (israela_verification).";
    } else if (lower.includes("not in allowed") || lower.includes("recipient")) {
      reason = "המספר לא ברשימת בודקים ב-Meta. הוסף/י אותו ב-WhatsApp Manager → API Setup.";
    } else if (lower.includes("expired") || lower.includes("session has expired") || lower.includes("invalid oauth")) {
      reason = "טוקן WhatsApp פג תוקף. צור/י Access Token חדש ב-Meta.";
    }

    return {sent: false, reason};
  } catch (error) {
    logger.error("WhatsApp OTP request failed.", {phone: normalizedPhone, error});
    return {sent: false, reason: "שליחת WhatsApp נכשלה. נסה/י שוב בעוד דקה."};
  }
}

async function deliverPhoneAuthCode(normalizedPhone, code) {
  const username = String(process.env.INFORU_USERNAME || "").trim();
  const apiToken = String(process.env.INFORU_API_TOKEN || "").trim();
  const sender = String(process.env.INFORU_SENDER || "Israela").trim();

  if (!username || !apiToken) {
    return {sent: false, reason: "שליחת SMS לא הוגדרה בשרת (InforU)."};
  }

  const message = `${code} הוא קוד האימות שלך לישראלה. תקף 10 דקות.`;
  const xml = [
    "<Inforu>",
    "<User>",
    `<UserName>${escapeXml(username)}</UserName>`,
    `<ApiToken>${escapeXml(apiToken)}</ApiToken>`,
    "</User>",
    "<Content>",
    `<Message>${escapeXml(message)}</Message>`,
    "</Content>",
    "<Recipients>",
    `<PhoneNumber>${escapeXml(normalizedPhone)}</PhoneNumber>`,
    "</Recipients>",
    "<Settings>",
    `<Sender>${escapeXml(sender)}</Sender>`,
    "<IgnoreUnsubscribeCheck>true</IgnoreUnsubscribeCheck>",
    "</Settings>",
    "</Inforu>",
  ].join("");

  try {
    const body = new URLSearchParams({InforuXML: xml});
    const response = await fetch("https://api.inforu.co.il/SendMessageXml.ashx", {
      method: "POST",
      headers: {
        "Content-Type": "application/x-www-form-urlencoded; charset=utf-8",
      },
      body: body.toString(),
    });
    const responseText = await response.text();
    const parsed = parseInforuResponse(responseText);

    if (parsed.status === 1) {
      return {sent: true, channel: "inforu"};
    }

    logger.error("InforU SMS send failed.", {
      phone: normalizedPhone,
      status: parsed.status,
      description: parsed.description,
      responseText,
    });

    if (parsed.status === -2) {
      return {sent: false, reason: "פרטי InforU שגויים (שם משתמש או API Token)."};
    }

    return {
      sent: false,
      reason: parsed.description || "שליחת SMS נכשלה.",
    };
  } catch (error) {
    logger.error("InforU SMS request failed.", {phone: normalizedPhone, error});
    return {sent: false, reason: "שליחת SMS נכשלה. נסה/י שוב בעוד דקה."};
  }
}

async function getOrCreatePhoneAuthUser(e164Phone, normalizedPhone) {
  try {
    const existing = await admin.auth().getUserByPhoneNumber(e164Phone);
    return existing;
  } catch (error) {
    if (error?.code !== "auth/user-not-found") {
      throw error;
    }
  }

  const profileSnapshot = await db.collection("users")
    .where("authPhoneNormalized", "==", normalizedPhone)
    .limit(1)
    .get();

  if (!profileSnapshot.empty) {
    const uid = profileSnapshot.docs[0].id;
    try {
      const existing = await admin.auth().getUser(uid);
      if (!existing.phoneNumber) {
        await admin.auth().updateUser(uid, {phoneNumber: e164Phone});
      }
      return await admin.auth().getUser(uid);
    } catch (error) {
      if (error?.code !== "auth/user-not-found") {
        throw error;
      }
    }
  }

  return admin.auth().createUser({
    phoneNumber: e164Phone,
  });
}

async function resolveCallableUserId(request) {
  if (request.auth?.uid) {
    return request.auth.uid;
  }

  const explicitToken = String(request.data?.idToken || "").trim();
  if (!explicitToken) {
    return null;
  }

  try {
    const decoded = await admin.auth().verifyIdToken(explicitToken);
    return decoded.uid || null;
  } catch (error) {
    logger.warn("Explicit callable idToken verification failed.", {error});
    return null;
  }
}

async function deliverEmailAuthCode(email, code) {
  const supportEmail = String(process.env.SUPPORT_EMAIL || "support@israelaapp.com").trim();
  const subject = "קוד אימות ישראלה";
  const text = `קוד האימות שלך לישראלה: ${code}\n\n6 ספרות אקראיות — תקף 10 דקות.\nאם לא ביקשת קוד — התעלם/י מהודעה זו.`;
  const html = `
    <div dir="rtl" style="font-family:Arial,sans-serif;line-height:1.6">
      <h2>ישראלה — אימות מייל</h2>
      <p>קוד האימות שלך (6 ספרות):</p>
      <p style="font-size:32px;font-weight:bold;letter-spacing:6px">${code}</p>
      <p>הקוד אקראי ומאמת שהמייל שלך אמיתי. תקף 10 דקות.</p>
      <p style="color:#666">אם לא ביקשת קוד — התעלם/י מהודעה זו.</p>
      <p style="color:#888;font-size:13px;margin-top:24px">ישראלה · <a href="mailto:${supportEmail}">${supportEmail}</a></p>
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
        replyTo: supportEmail,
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
