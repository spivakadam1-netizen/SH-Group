#!/usr/bin/env node
/**
 * Usage:
 *   node scripts/approve-user.js --phone 0508989899
 *   node scripts/approve-user.js --email spivakadam1@gmail.com
 *
 * Requires Application Default Credentials, e.g.:
 *   gcloud auth application-default login
 *   export GOOGLE_APPLICATION_CREDENTIALS=/path/to/service-account.json
 */

const admin = require("firebase-admin");

const projectId = process.env.GCLOUD_PROJECT || process.env.GCP_PROJECT || "israela-2e902";

function readArg(flag) {
  const index = process.argv.indexOf(flag);
  if (index === -1 || !process.argv[index + 1]) {
    return "";
  }
  return String(process.argv[index + 1]).trim();
}

function normalizePhone(phone) {
  let digits = String(phone || "").replace(/\D/g, "");
  if (digits.startsWith("972")) {
    digits = `0${digits.slice(3)}`;
  }
  return digits.slice(0, 10);
}

function normalizeEmail(email) {
  return String(email || "").trim().toLowerCase();
}

async function findUserId(db, phone, email) {
  const normalizedPhone = normalizePhone(phone);
  const normalizedEmail = normalizeEmail(email);

  if (normalizedPhone) {
    for (const field of ["phone", "loginPhone"]) {
      const snap = await db.collection("users").where(field, "==", normalizedPhone).limit(1).get();
      if (!snap.empty) {
        return snap.docs[0].id;
      }
    }
  }

  if (normalizedEmail) {
    for (const field of ["email", "loginEmail"]) {
      const snap = await db.collection("users").where(field, "==", normalizedEmail).limit(1).get();
      if (!snap.empty) {
        return snap.docs[0].id;
      }
    }
  }

  return null;
}

async function approveUser(db, userId) {
  const ref = db.collection("users").doc(userId);
  const doc = await ref.get();
  if (!doc.exists) {
    throw new Error("USER_NOT_FOUND");
  }

  const data = doc.data() || {};
  if (data.identityVerificationStatus === "approved" && data.canEnterApplication === true) {
    return { userId, alreadyApproved: true };
  }

  await ref.set(
    {
      identityVerificationStatus: "approved",
      canEnterApplication: true,
      identityApprovedAt: admin.firestore.FieldValue.serverTimestamp(),
      identityReviewedAt: admin.firestore.FieldValue.serverTimestamp(),
      identityReviewedBy: "scripts/approve-user.js",
    },
    { merge: true },
  );

  const presence = {
    userId,
    lastKnownArea: data.lastKnownArea || "",
    locationGroupKey: data.locationGroupKey || "",
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  };
  if (typeof data.lastAreaLatitude === "number" && typeof data.lastAreaLongitude === "number") {
    presence.lastAreaLatitude = data.lastAreaLatitude;
    presence.lastAreaLongitude = data.lastAreaLongitude;
  }
  if (presence.lastKnownArea) {
    await db.collection("publicPresence").doc(userId).set(presence, { merge: true });
  }

  return { userId, alreadyApproved: false };
}

async function main() {
  const phone = readArg("--phone");
  const email = readArg("--email");

  if (!phone && !email) {
    console.error("Provide --phone and/or --email");
    process.exit(1);
  }

  admin.initializeApp({ projectId });
  const db = admin.firestore();

  const userId = await findUserId(db, phone, email);
  if (!userId) {
    console.error("USER_NOT_FOUND");
    process.exit(1);
  }

  const result = await approveUser(db, userId);
  console.log(JSON.stringify({ ok: true, ...result }, null, 2));
}

main().catch((error) => {
  console.error(error.message || error);
  process.exit(1);
});
