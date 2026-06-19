// Cloud Functions callables — la ÚNICA autoridad que muta puntos.
// Usan Admin SDK (que ignora las Security Rules) para escribir el ledger.

import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import {
  FieldValue,
  getFirestore,
  QueryDocumentSnapshot,
  Timestamp,
} from "firebase-admin/firestore";
import { setGlobalOptions } from "firebase-functions/v2";
import { CallableRequest, HttpsError, onCall } from "firebase-functions/v2/https";

import { DEFAULT_CONFIG } from "./economy/config";
import {
  balance,
  computeStreakDays,
  evaluateApproval,
  evaluateSpend,
  RejectReason,
} from "./economy/engine";
import {
  Evidence,
  LedgerEntry,
  QualityRating,
  TaskInstance,
  TaskTemplate,
  UserRole,
} from "./economy/models";
import { hashPin, verifyPinHash } from "./pin";

initializeApp();
setGlobalOptions({ region: "europe-west1", maxInstances: 10 });
const db = getFirestore();

const LOCK_THRESHOLD = 5;
const LOCK_MS = 5 * 60 * 1000;

// ---- Helpers ---------------------------------------------------------------

function tokenRole(req: CallableRequest): UserRole | undefined {
  return req.auth?.token.role as UserRole | undefined;
}

function tokenFamily(req: CallableRequest): string | undefined {
  return req.auth?.token.familyId as string | undefined;
}

function requireFamily(req: CallableRequest): string {
  const fam = tokenFamily(req);
  if (!fam) throw new HttpsError("unauthenticated", "Sin familia en el token");
  return fam;
}

function entryFromDoc(d: QueryDocumentSnapshot): LedgerEntry {
  const x = d.data();
  return {
    id: d.id,
    type: x.type,
    points: x.points,
    at: (x.at as Timestamp).toDate(),
    sourceId: x.sourceId,
    templateId: x.templateId,
    gameMinutes: x.gameMinutes,
    evidenceHash: x.evidenceHash,
    note: x.note,
  };
}

// Mapea un rechazo del motor a un error de la función (mismo "reason" legible).
function rejectToHttps(reason: RejectReason, message?: string): HttpsError {
  const code =
    reason === RejectReason.notAuthorized
      ? "permission-denied"
      : reason === RejectReason.alreadyApproved
        ? "already-exists"
        : "failed-precondition";
  return new HttpsError(code, message ?? reason, { reason });
}

// ============================================================================
//  Autenticación por PIN
// ============================================================================

/** Verifica el PIN de un perfil y devuelve un custom token con claims de rol. */
export const verifyPin = onCall(async (req) => {
  const { familyId, profileId, pin } = req.data ?? {};
  if (!familyId || !profileId || !pin) {
    throw new HttpsError("invalid-argument", "Faltan familyId/profileId/pin");
  }

  const ref = db.doc(`families/${familyId}/secrets/${profileId}`);
  const snap = await ref.get();
  if (!snap.exists) throw new HttpsError("not-found", "Perfil no existe");
  const s = snap.data()!;

  const now = Date.now();
  if (s.lockedUntil && (s.lockedUntil as Timestamp).toMillis() > now) {
    throw new HttpsError("permission-denied", "Bloqueado temporalmente por intentos");
  }

  if (!verifyPinHash(pin, s.salt, s.hash)) {
    const attempts = (s.failedAttempts ?? 0) + 1;
    const update: Record<string, unknown> = { failedAttempts: attempts };
    if (attempts >= LOCK_THRESHOLD) {
      update.lockedUntil = Timestamp.fromMillis(now + LOCK_MS);
      update.failedAttempts = 0;
    }
    await ref.update(update);
    throw new HttpsError("permission-denied", "PIN incorrecto");
  }

  await ref.update({ failedAttempts: 0, lockedUntil: null });
  const token = await getAuth().createCustomToken(s.uid, {
    role: s.role,
    familyId,
  });
  return { token };
});

/** Crea/actualiza el PIN de un perfil. Solo el padre puede hacerlo. */
export const setPin = onCall(async (req) => {
  if (tokenRole(req) !== "parent") {
    throw new HttpsError("permission-denied", "Solo el padre puede fijar PINs");
  }
  const familyId = requireFamily(req);
  const { profileId, uid, targetRole, pin } = req.data ?? {};
  if (!profileId || !uid || !targetRole || !pin) {
    throw new HttpsError("invalid-argument", "Faltan datos del perfil");
  }
  const { salt, hash } = hashPin(pin);
  await db.doc(`families/${familyId}/secrets/${profileId}`).set({
    uid,
    role: targetRole,
    salt,
    hash,
    failedAttempts: 0,
    lockedUntil: null,
  });
  return { ok: true };
});

// ============================================================================
//  Aprobar tarea (padre/tutor) — acredita puntos en el ledger
// ============================================================================

export const approveTask = onCall(async (req) => {
  const role = tokenRole(req);
  if (role !== "parent" && role !== "tutor") {
    throw new HttpsError("permission-denied", "Solo padre/tutor puede aprobar");
  }
  const familyId = requireFamily(req);
  const { instanceId, quality } = req.data ?? {};
  if (!instanceId) throw new HttpsError("invalid-argument", "Falta instanceId");

  const result = await db.runTransaction(async (t) => {
    const instRef = db.doc(`families/${familyId}/taskInstances/${instanceId}`);
    const instSnap = await t.get(instRef);
    if (!instSnap.exists) throw new HttpsError("not-found", "Instancia no existe");
    const inst = instSnap.data()!;
    const childUid: string = inst.childUid;

    const tplRef = db.doc(`families/${familyId}/taskTemplates/${inst.templateId}`);
    const tplSnap = await t.get(tplRef);
    if (!tplSnap.exists) throw new HttpsError("not-found", "Plantilla no existe");
    const tplData = tplSnap.data()!;

    // Idempotencia fuerte: id determinista por instancia.
    const entryId = `earn_${instanceId}`;
    const entryRef = db.doc(`families/${familyId}/ledgerEntries/${entryId}`);

    // Ledger completo del niño (la fuente de verdad; a escala familiar es pequeño).
    const ledgerSnap = await t.get(
      db.collection(`families/${familyId}/ledgerEntries`).where("childUid", "==", childUid)
    );
    const ledger = ledgerSnap.docs.map(entryFromDoc);

    const evidence: Evidence | undefined = inst.evidence
      ? {
          type: inst.evidence.type,
          hash: inst.evidence.hash,
          capturedAt: (inst.evidence.capturedAt as Timestamp).toDate(),
        }
      : undefined;

    const template: TaskTemplate = {
      id: tplSnap.id,
      title: tplData.title,
      estimatedMinutes: tplData.estimatedMinutes,
      tier: tplData.tier,
      requiresEvidence: tplData.requiresEvidence ?? false,
      evidenceType: tplData.evidenceType ?? "none",
    };
    const instance: TaskInstance = { id: instanceId, templateId: inst.templateId, evidence };

    const now = new Date();
    // La racha se calcula en el servidor desde el ledger (nunca la envía el cliente).
    const streakDays = computeStreakDays(ledger, now);
    const decision = evaluateApproval({
      config: DEFAULT_CONFIG,
      ledger,
      actorRole: role,
      instance,
      template,
      quality: (quality ?? "ok") as QualityRating,
      streakDays,
      now,
    });
    if (!decision.ok) throw rejectToHttps(decision.reason, decision.message);

    const { granted, requested, evidenceHash, note } = decision.value;
    const newBalance = balance(ledger) + granted;

    t.create(entryRef, {
      type: "earn",
      points: granted,
      at: Timestamp.fromDate(now),
      sourceId: instanceId,
      templateId: inst.templateId,
      childUid,
      evidenceHash: evidenceHash ?? null,
      note: note ?? null,
    });
    t.update(instRef, {
      status: "approved",
      approvedAt: Timestamp.fromDate(now),
      approvedBy: req.auth!.uid,
    });
    t.set(
      db.doc(`families/${familyId}/wallets/${childUid}`),
      { balance: newBalance, updatedAt: FieldValue.serverTimestamp() },
      { merge: true }
    );

    return { granted, requested, balance: newBalance };
  });

  return result;
});

// ============================================================================
//  Gastar tiempo de juego (niño) — debita el ledger
// ============================================================================

export const spendGameTime = onCall(async (req) => {
  const role = tokenRole(req);
  if (!role) throw new HttpsError("unauthenticated", "Sin sesión");
  const familyId = requireFamily(req);
  const { minutes } = req.data ?? {};
  const childUid: string = req.data?.childUid ?? req.auth!.uid;

  if (role === "child" && childUid !== req.auth!.uid) {
    throw new HttpsError("permission-denied", "Un niño solo gasta su propio saldo");
  }

  const result = await db.runTransaction(async (t) => {
    // Conduct hold: campo en el doc de miembro, gestionado por el padre.
    const memberSnap = await t.get(db.doc(`families/${familyId}/members/${childUid}`));
    const holdUntil = memberSnap.exists
      ? (memberSnap.data()!.conductHoldUntil as Timestamp | undefined)
      : undefined;
    const now = new Date();
    const conductHoldActive = !!holdUntil && holdUntil.toMillis() > now.getTime();

    const ledgerSnap = await t.get(
      db.collection(`families/${familyId}/ledgerEntries`).where("childUid", "==", childUid)
    );
    const ledger = ledgerSnap.docs.map(entryFromDoc);

    const decision = evaluateSpend({
      config: DEFAULT_CONFIG,
      ledger,
      minutes: minutes ?? 0,
      now,
      conductHoldActive,
    });
    if (!decision.ok) throw rejectToHttps(decision.reason, decision.message);

    const { cost } = decision.value;
    const entryRef = db.collection(`families/${familyId}/ledgerEntries`).doc();
    const newBalance = balance(ledger) - cost;

    t.create(entryRef, {
      type: "spend",
      points: -cost,
      at: Timestamp.fromDate(now),
      sourceId: entryRef.id,
      gameMinutes: minutes,
      childUid,
    });
    t.set(
      db.doc(`families/${familyId}/wallets/${childUid}`),
      { balance: newBalance, updatedAt: FieldValue.serverTimestamp() },
      { merge: true }
    );

    return { spentMinutes: minutes, balance: newBalance };
  });

  return result;
});
