// Bootstrap de una sola vez: crea la familia, el primer padre y un niño,
// les asigna los custom claims y siembra sus PINs (hasheados).
//
// Resuelve el chicken-and-egg: setPin exige un padre con claims, pero el primer
// padre no los tiene aún. Este script usa el Admin SDK directamente.
//
// Uso:
//   export GOOGLE_APPLICATION_CREDENTIALS=/ruta/serviceAccount.json
//   FAMILY_ID=casa PARENT_PIN=123456 CHILD_PIN=654321 CHILD_NICK=Pibe \
//     node scripts/bootstrap.mjs
//
// Descarga el serviceAccount.json desde:
//   Firebase Console > Project settings > Service accounts > Generate new key

import { randomBytes, scryptSync } from "node:crypto";
import { initializeApp, applicationDefault } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore, FieldValue } from "firebase-admin/firestore";

function hashPin(pin) {
  const salt = randomBytes(16).toString("hex");
  const hash = scryptSync(pin, salt, 64).toString("hex");
  return { salt, hash };
}

const familyId = process.env.FAMILY_ID ?? "casa";
const parentPin = process.env.PARENT_PIN;
const childPin = process.env.CHILD_PIN;
const childNick = process.env.CHILD_NICK ?? "Niño";

if (!parentPin || !childPin) {
  console.error("Faltan PARENT_PIN y/o CHILD_PIN");
  process.exit(1);
}

initializeApp({ credential: applicationDefault() });
const auth = getAuth();
const db = getFirestore();

async function makeProfile(displayName, role) {
  const user = await auth.createUser({ displayName });
  await auth.setCustomUserClaims(user.uid, { role, familyId });
  return user.uid;
}

const parentUid = await makeProfile("Padre", "parent");
const childUid = await makeProfile(childNick, "child");

await db.doc(`families/${familyId}`).set({
  createdAt: FieldValue.serverTimestamp(),
  name: familyId,
});

await db.doc(`families/${familyId}/members/${parentUid}`).set({
  role: "parent",
  displayName: "Padre",
});
await db.doc(`families/${familyId}/members/${childUid}`).set({
  role: "child",
  displayName: childNick,
});

const parentSecret = hashPin(parentPin);
const childSecret = hashPin(childPin);
await db.doc(`families/${familyId}/secrets/parent`).set({
  uid: parentUid,
  role: "parent",
  ...parentSecret,
  failedAttempts: 0,
  lockedUntil: null,
});
await db.doc(`families/${familyId}/secrets/child`).set({
  uid: childUid,
  role: "child",
  ...childSecret,
  failedAttempts: 0,
  lockedUntil: null,
});

console.log("Bootstrap OK");
console.log("  familyId  :", familyId);
console.log("  parent uid:", parentUid, " (profileId: 'parent')");
console.log("  child  uid:", childUid, " (profileId: 'child')");
console.log("La app inicia sesión con verifyPin({ familyId, profileId, pin }).");
process.exit(0);
