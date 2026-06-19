// Worker autoritativo de child_goal sobre Cloudflare + D1.
// Es la ÚNICA autoridad que muta puntos. El cliente solo presenta su JWT y
// consume estos endpoints; nunca calcula ni escribe el ledger directamente.

import { Hono } from "hono";
import { cors } from "hono/cors";

import { Claims, signJwt, verifyJwt } from "./auth/jwt";
import { verifyPinHash } from "./auth/pin";
import { Env, loadLedger } from "./db";
import { DEFAULT_CONFIG } from "./economy/config";
import {
  balance,
  computeStreakDays,
  evaluateApproval,
  evaluateSpend,
  RejectReason,
} from "./economy/engine";
import {
  EvidenceType,
  QualityRating,
  TaskInstance,
  TaskTemplate,
} from "./economy/models";

type Vars = { claims: Claims };
const app = new Hono<{ Bindings: Env; Variables: Vars }>();

app.use("*", cors());

const LOCK_THRESHOLD = 5;
const LOCK_MS = 5 * 60 * 1000;
const TOKEN_TTL_SECONDS = 30 * 24 * 60 * 60; // 30 días (app doméstica)
const MAX_PENDING_REDEMPTIONS = 5; // solicitudes de canje pendientes por niño
const DEFAULT_COOLDOWN_MIN = 10; // espera entre solicitudes (override con REDEMPTION_COOLDOWN_MIN)

// HTTP status según el motivo del rechazo del motor.
function statusFor(reason: RejectReason): 403 | 409 | 422 {
  if (reason === RejectReason.notAuthorized) return 403;
  if (reason === RejectReason.alreadyApproved) return 409;
  return 422;
}

async function sha256Hex(bytes: ArrayBuffer): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

// Ejecuta un canje (gasto de tiempo). Reutilizado por el canje directo y por la
// aprobación de una solicitud. Valida ventana, conducta, tope diario y saldo.
type SpendResult =
  | { ok: true; balance: number }
  | { ok: false; status: 403 | 409 | 422; error: string; reason?: RejectReason };

async function performSpend(
  env: Env,
  familyId: string,
  childUid: string,
  minutes: number,
  opts?: { enforceWindow?: boolean }
): Promise<SpendResult> {
  const member = await env.DB.prepare(
    "SELECT conduct_hold_until FROM members WHERE family_id = ? AND uid = ?"
  )
    .bind(familyId, childUid)
    .first<{ conduct_hold_until: number | null }>();
  const now = new Date();
  const conductHoldActive =
    !!member?.conduct_hold_until && member.conduct_hold_until > now.getTime();

  const ledger = await loadLedger(env, familyId, childUid);
  const decision = evaluateSpend({
    config: DEFAULT_CONFIG,
    ledger,
    minutes,
    now,
    conductHoldActive,
    enforceWindow: (opts?.enforceWindow ?? true) && env.ENFORCE_TIME_WINDOWS !== "false",
    timeZone: env.FAMILY_TZ,
  });
  if (!decision.ok) {
    return {
      ok: false,
      status: statusFor(decision.reason),
      error: decision.message ?? decision.reason,
      reason: decision.reason,
    };
  }

  const { cost } = decision.value;
  const newBalance = balance(ledger) - cost;
  const entryId = crypto.randomUUID();
  await env.DB.batch([
    env.DB.prepare(
      `INSERT INTO ledger_entries
         (id, family_id, child_uid, type, points, at, source_id, game_minutes)
       VALUES (?, ?, ?, 'spend', ?, ?, ?, ?)`
    ).bind(entryId, familyId, childUid, -cost, now.getTime(), entryId, minutes),
    env.DB.prepare(
      `INSERT INTO wallets (family_id, child_uid, balance, updated_at)
       VALUES (?, ?, ?, ?)
       ON CONFLICT(family_id, child_uid) DO UPDATE SET balance = ?, updated_at = ?`
    ).bind(familyId, childUid, newBalance, now.getTime(), newBalance, now.getTime()),
  ]);
  return { ok: true, balance: newBalance };
}

// ============================================================================
//  Público: login por PIN
// ============================================================================

app.post("/verifyPin", async (c) => {
  const { familyId, profileId, pin } = await c.req.json().catch(() => ({}));
  if (!familyId || !profileId || !pin) {
    return c.json({ error: "Faltan familyId/profileId/pin" }, 400);
  }
  const row = await c.env.DB.prepare(
    "SELECT * FROM secrets WHERE family_id = ? AND profile_id = ?"
  )
    .bind(familyId, profileId)
    .first<{
      uid: string;
      role: Claims["role"];
      salt: string;
      hash: string;
      failed_attempts: number;
      locked_until: number | null;
    }>();
  if (!row) return c.json({ error: "Perfil no existe" }, 404);

  const now = Date.now();
  if (row.locked_until && row.locked_until > now) {
    return c.json({ error: "Bloqueado temporalmente por intentos" }, 403);
  }

  if (!(await verifyPinHash(pin, row.salt, row.hash))) {
    const attempts = (row.failed_attempts ?? 0) + 1;
    if (attempts >= LOCK_THRESHOLD) {
      await c.env.DB.prepare(
        "UPDATE secrets SET failed_attempts = 0, locked_until = ? WHERE family_id = ? AND profile_id = ?"
      )
        .bind(now + LOCK_MS, familyId, profileId)
        .run();
    } else {
      await c.env.DB.prepare(
        "UPDATE secrets SET failed_attempts = ? WHERE family_id = ? AND profile_id = ?"
      )
        .bind(attempts, familyId, profileId)
        .run();
    }
    return c.json({ error: "PIN incorrecto" }, 403);
  }

  await c.env.DB.prepare(
    "UPDATE secrets SET failed_attempts = 0, locked_until = NULL WHERE family_id = ? AND profile_id = ?"
  )
    .bind(familyId, profileId)
    .run();

  const claims: Claims = {
    uid: row.uid,
    role: row.role,
    familyId,
    exp: Math.floor(now / 1000) + TOKEN_TTL_SECONDS,
  };
  const token = await signJwt(claims, c.env.JWT_SECRET);
  return c.json({ token, role: row.role, familyId, uid: row.uid });
});

// ============================================================================
//  A partir de aquí, todo exige token válido
// ============================================================================

app.use("*", async (c, next) => {
  const h = c.req.header("Authorization");
  if (!h?.startsWith("Bearer ")) return c.json({ error: "Sin token" }, 401);
  const claims = await verifyJwt(h.slice(7), c.env.JWT_SECRET);
  if (!claims) return c.json({ error: "Token inválido" }, 401);
  c.set("claims", claims);
  await next();
});

function isParentOrTutor(c: { get: (k: "claims") => Claims }): boolean {
  const r = c.get("claims").role;
  return r === "parent" || r === "tutor";
}

// ---- Lecturas --------------------------------------------------------------

app.get("/templates", async (c) => {
  const fam = c.get("claims").familyId;
  const { results } = await c.env.DB.prepare(
    "SELECT * FROM task_templates WHERE family_id = ?"
  )
    .bind(fam)
    .all();
  return c.json(results ?? []);
});

app.get("/wallet", async (c) => {
  const claims = c.get("claims");
  const childUid = c.req.query("childUid") ?? claims.uid;
  const row = await c.env.DB.prepare(
    "SELECT balance FROM wallets WHERE family_id = ? AND child_uid = ?"
  )
    .bind(claims.familyId, childUid)
    .first<{ balance: number }>();
  return c.json({ balance: row?.balance ?? 0 });
});

app.get("/pending", async (c) => {
  if (!isParentOrTutor(c)) return c.json({ error: "Solo padre/tutor" }, 403);
  const fam = c.get("claims").familyId;
  const { results } = await c.env.DB.prepare(
    "SELECT * FROM task_instances WHERE family_id = ? AND status = 'pendingApproval' ORDER BY created_at"
  )
    .bind(fam)
    .all();
  return c.json(results ?? []);
});

app.get("/children", async (c) => {
  if (!isParentOrTutor(c)) return c.json({ error: "Solo padre/tutor" }, 403);
  const fam = c.get("claims").familyId;
  const { results } = await c.env.DB.prepare(
    "SELECT uid, display_name, conduct_hold_until FROM members WHERE family_id = ? AND role = 'child'"
  )
    .bind(fam)
    .all();
  return c.json(results ?? []);
});

// Historial (ledger) de un niño: ganancias y canjes con su detalle.
app.get("/ledger", async (c) => {
  const claims = c.get("claims");
  const childUid = c.req.query("childUid") ?? claims.uid;
  if (claims.role === "child" && childUid !== claims.uid) {
    return c.json({ error: "Un niño solo ve su propio historial" }, 403);
  }
  const { results } = await c.env.DB.prepare(
    `SELECT id, type, points, at, game_minutes, title, quality, feedback
     FROM ledger_entries WHERE family_id = ? AND child_uid = ?
     ORDER BY at DESC LIMIT 100`
  )
    .bind(claims.familyId, childUid)
    .all();
  return c.json(results ?? []);
});

// Notificaciones del niño: tareas aprobadas/rechazadas y canjes resueltos.
app.get("/notifications", async (c) => {
  const claims = c.get("claims");
  const childUid =
    claims.role === "child" ? claims.uid : (c.req.query("childUid") ?? claims.uid);
  if (claims.role === "child" && childUid !== claims.uid) {
    return c.json({ error: "Solo tus notificaciones" }, 403);
  }
  const seenRow = await c.env.DB.prepare(
    "SELECT notifications_seen_at FROM members WHERE family_id = ? AND uid = ?"
  )
    .bind(claims.familyId, childUid)
    .first<{ notifications_seen_at: number }>();
  const seenAt = seenRow?.notifications_seen_at ?? 0;
  const tasks = await c.env.DB.prepare(
    `SELECT ti.title AS title, ti.status AS status,
            COALESCE(ti.approved_at, ti.created_at) AS at,
            le.points AS points, le.feedback AS feedback
     FROM task_instances ti
     LEFT JOIN ledger_entries le ON le.source_id = ti.id AND le.type = 'earn'
     WHERE ti.family_id = ? AND ti.child_uid = ? AND ti.status IN ('approved','rejected')
     ORDER BY at DESC LIMIT 30`
  )
    .bind(claims.familyId, childUid)
    .all();
  const reds = await c.env.DB.prepare(
    `SELECT minutes, status, decided_at AS at FROM redemptions
     WHERE family_id = ? AND child_uid = ? AND status IN ('approved','rejected')
     ORDER BY at DESC LIMIT 30`
  )
    .bind(claims.familyId, childUid)
    .all();

  const items = [
    ...(tasks.results ?? []).map((t: Record<string, unknown>) => ({
      kind: "task",
      title: t.title,
      status: t.status,
      points: t.points,
      feedback: t.feedback,
      at: t.at,
    })),
    ...(reds.results ?? []).map((r: Record<string, unknown>) => ({
      kind: "redemption",
      minutes: r.minutes,
      status: r.status,
      at: r.at,
    })),
  ]
    .filter((i) => ((i.at as number) ?? 0) > seenAt)
    .sort((a, b) => ((b.at as number) ?? 0) - ((a.at as number) ?? 0))
    .slice(0, 40);
  return c.json(items);
});

// Marca todas las novedades actuales como vistas (las quita de la vista).
app.post("/notifications/seen", async (c) => {
  const claims = c.get("claims");
  await c.env.DB.prepare(
    "UPDATE members SET notifications_seen_at = ? WHERE family_id = ? AND uid = ?"
  )
    .bind(Date.now(), claims.familyId, claims.uid)
    .run();
  return c.json({ ok: true });
});

// ---- Acciones del niño -----------------------------------------------------

app.post("/tasks/done", async (c) => {
  const claims = c.get("claims");
  const body = await c.req.json().catch(() => ({}));
  const templateId = body.templateId as string | undefined;
  if (!templateId) return c.json({ error: "Falta templateId" }, 400);

  const tpl = await c.env.DB.prepare(
    "SELECT * FROM task_templates WHERE family_id = ? AND id = ?"
  )
    .bind(claims.familyId, templateId)
    .first<{
      title: string;
      estimated_minutes: number;
      tier: string;
      requires_evidence: number;
      evidence_type: string;
      max_per_day: number;
      allowed_weekdays: string;
    }>();
  if (!tpl) return c.json({ error: "Plantilla no existe" }, 404);

  const childUid = claims.role === "child" ? claims.uid : (body.childUid as string);
  const now = new Date();

  // Periodicidad: día permitido y máximo por día.
  const weekday = now.getDay() === 0 ? 7 : now.getDay(); // 1=lun..7=dom
  const allowed = (tpl.allowed_weekdays ?? "").split(",").filter((s) => s);
  if (allowed.length > 0 && !allowed.includes(String(weekday))) {
    return c.json({ error: "Hoy no aplica esta tarea" }, 422);
  }
  // Sin máximo propio -> aplica el tope por defecto (5/día).
  const effectiveMax =
    tpl.max_per_day && tpl.max_per_day > 0
      ? tpl.max_per_day
      : DEFAULT_CONFIG.defaultMaxPerDay;
  {
    const startOfDay = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    const countRow = await c.env.DB.prepare(
      `SELECT COUNT(*) AS n FROM task_instances
       WHERE family_id = ? AND template_id = ? AND child_uid = ?
         AND status != 'rejected' AND created_at >= ?`
    )
      .bind(claims.familyId, templateId, childUid, startOfDay)
      .first<{ n: number }>();
    if ((countRow?.n ?? 0) >= effectiveMax) {
      return c.json({ error: "Ya hiciste esta tarea el máximo de veces hoy" }, 422);
    }
  }

  const id = crypto.randomUUID();
  const ev = body.evidence as
    | { type: string; hash: string; capturedAt: number }
    | undefined;

  await c.env.DB.prepare(
    `INSERT INTO task_instances
       (id, family_id, template_id, child_uid, title, estimated_minutes, tier,
        status, evidence_type, evidence_hash, evidence_captured_at, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, 'pendingApproval', ?, ?, ?, ?)`
  )
    .bind(
      id,
      claims.familyId,
      templateId,
      childUid,
      tpl.title,
      tpl.estimated_minutes,
      tpl.tier,
      ev?.type ?? null,
      ev?.hash ?? null,
      ev?.capturedAt ?? null,
      now.getTime()
    )
    .run();
  return c.json({ instanceId: id });
});

app.post("/spendGameTime", async (c) => {
  const claims = c.get("claims");
  const body = await c.req.json().catch(() => ({}));
  const minutes = Number(body.minutes ?? 0);
  const childUid = claims.role === "child" ? claims.uid : (body.childUid as string);
  if (claims.role === "child" && childUid !== claims.uid) {
    return c.json({ error: "Un niño solo gasta su propio saldo" }, 403);
  }
  if (minutes <= 0) return c.json({ error: "Minutos debe ser > 0" }, 422);

  // Si la familia exige aprobación, se crea una solicitud pendiente (sin gastar).
  const fam = await c.env.DB.prepare(
    "SELECT redemptions_need_approval FROM families WHERE id = ?"
  )
    .bind(claims.familyId)
    .first<{ redemptions_need_approval: number }>();
  if (fam?.redemptions_need_approval) {
    // Cooldown: tiempo mínimo entre solicitudes, medido desde la última creada
    // (sin importar su resultado). Evita el reenvío en ráfaga aunque se rechacen.
    const cooldownMin = Number(c.env.REDEMPTION_COOLDOWN_MIN ?? DEFAULT_COOLDOWN_MIN);
    if (cooldownMin > 0) {
      const last = await c.env.DB.prepare(
        "SELECT MAX(created_at) AS last FROM redemptions WHERE family_id = ? AND child_uid = ?"
      )
        .bind(claims.familyId, childUid)
        .first<{ last: number | null }>();
      const cooldownMs = cooldownMin * 60 * 1000;
      const elapsed = Date.now() - (last?.last ?? 0);
      if (last?.last && elapsed < cooldownMs) {
        const waitMin = Math.ceil((cooldownMs - elapsed) / 60000);
        return c.json(
          {
            error: `Espera ${waitMin} min antes de pedir otro canje.`,
            reason: "cooldown",
          },
          429
        );
      }
    }
    // Tope de solicitudes pendientes por niño: evita que inunde la cola del padre.
    const pending = await c.env.DB.prepare(
      "SELECT COUNT(*) AS n FROM redemptions WHERE family_id = ? AND child_uid = ? AND status = 'pending'"
    )
      .bind(claims.familyId, childUid)
      .first<{ n: number }>();
    if ((pending?.n ?? 0) >= MAX_PENDING_REDEMPTIONS) {
      return c.json(
        {
          error: `Ya tienes ${MAX_PENDING_REDEMPTIONS} solicitudes pendientes. Espera a que tu papá/mamá las resuelva.`,
          reason: "tooManyPending",
        },
        429
      );
    }
    const reqId = crypto.randomUUID();
    await c.env.DB.prepare(
      `INSERT INTO redemptions (id, family_id, child_uid, minutes, status, created_at)
       VALUES (?, ?, ?, ?, 'pending', ?)`
    )
      .bind(reqId, claims.familyId, childUid, minutes, Date.now())
      .run();
    return c.json({ pending: true });
  }

  const result = await performSpend(c.env, claims.familyId, childUid, minutes);
  if (!result.ok) return c.json({ error: result.error, reason: result.reason }, result.status);
  return c.json({ spentMinutes: minutes, balance: result.balance });
});

// ---- Aprobar / rechazar (padre/tutor) --------------------------------------

app.post("/approveTask", async (c) => {
  if (!isParentOrTutor(c)) return c.json({ error: "Solo padre/tutor" }, 403);
  const claims = c.get("claims");
  const body = await c.req.json().catch(() => ({}));
  const instanceId = body.instanceId as string | undefined;
  const quality = (body.quality ?? "ok") as QualityRating;
  const feedback = body.feedback as string | undefined;
  if (!instanceId) return c.json({ error: "Falta instanceId" }, 400);

  const inst = await c.env.DB.prepare(
    "SELECT * FROM task_instances WHERE family_id = ? AND id = ?"
  )
    .bind(claims.familyId, instanceId)
    .first<{
      template_id: string;
      child_uid: string;
      status: string;
      evidence_type: string | null;
      evidence_hash: string | null;
      evidence_captured_at: number | null;
    }>();
  if (!inst) return c.json({ error: "Instancia no existe" }, 404);
  if (inst.status === "approved") return c.json({ error: "Ya aprobada" }, 409);

  const tpl = await c.env.DB.prepare(
    "SELECT * FROM task_templates WHERE family_id = ? AND id = ?"
  )
    .bind(claims.familyId, inst.template_id)
    .first<{
      title: string;
      estimated_minutes: number;
      tier: string;
      requires_evidence: number;
      evidence_type: string;
    }>();
  if (!tpl) return c.json({ error: "Plantilla no existe" }, 404);

  const childUid = inst.child_uid;
  const ledger = await loadLedger(c.env, claims.familyId, childUid);

  const template: TaskTemplate = {
    id: inst.template_id,
    title: tpl.title,
    estimatedMinutes: tpl.estimated_minutes,
    tier: tpl.tier as TaskTemplate["tier"],
    requiresEvidence: tpl.requires_evidence === 1,
    evidenceType: tpl.evidence_type as EvidenceType,
  };
  const instance: TaskInstance = {
    id: instanceId,
    templateId: inst.template_id,
    evidence: inst.evidence_hash
      ? {
          type: (inst.evidence_type ?? "none") as EvidenceType,
          hash: inst.evidence_hash,
          capturedAt: new Date(inst.evidence_captured_at ?? Date.now()),
        }
      : undefined,
  };

  const now = new Date();
  const streakDays = computeStreakDays(ledger, now);
  const decision = evaluateApproval({
    config: DEFAULT_CONFIG,
    ledger,
    actorRole: claims.role,
    instance,
    template,
    quality,
    streakDays,
    now,
  });
  if (!decision.ok) {
    return c.json({ error: decision.message, reason: decision.reason }, statusFor(decision.reason));
  }

  const { granted, requested, evidenceHash, note } = decision.value;
  const newBalance = balance(ledger) + granted;
  const entryId = `earn_${instanceId}`;

  await c.env.DB.batch([
    c.env.DB.prepare(
      `INSERT INTO ledger_entries
         (id, family_id, child_uid, type, points, at, source_id, template_id,
          evidence_hash, note, quality, feedback, title)
       VALUES (?, ?, ?, 'earn', ?, ?, ?, ?, ?, ?, ?, ?, ?)`
    ).bind(
      entryId,
      claims.familyId,
      childUid,
      granted,
      now.getTime(),
      instanceId,
      inst.template_id,
      evidenceHash ?? null,
      note ?? null,
      quality,
      feedback ?? null,
      tpl.title
    ),
    c.env.DB.prepare(
      "UPDATE task_instances SET status = 'approved', approved_at = ?, approved_by = ? WHERE id = ?"
    ).bind(now.getTime(), claims.uid, instanceId),
    c.env.DB.prepare(
      `INSERT INTO wallets (family_id, child_uid, balance, updated_at)
       VALUES (?, ?, ?, ?)
       ON CONFLICT(family_id, child_uid) DO UPDATE SET balance = ?, updated_at = ?`
    ).bind(claims.familyId, childUid, newBalance, now.getTime(), newBalance, now.getTime()),
  ]);

  return c.json({ granted, requested, balance: newBalance });
});

app.post("/tasks/:id/reject", async (c) => {
  if (!isParentOrTutor(c)) return c.json({ error: "Solo padre/tutor" }, 403);
  const claims = c.get("claims");
  await c.env.DB.prepare(
    "UPDATE task_instances SET status = 'rejected' WHERE family_id = ? AND id = ? AND status = 'pendingApproval'"
  )
    .bind(claims.familyId, c.req.param("id"))
    .run();
  return c.json({ ok: true });
});

// ---- Plantillas y conducta (padre/tutor) -----------------------------------

app.post("/templates", async (c) => {
  if (!isParentOrTutor(c)) return c.json({ error: "Solo padre/tutor" }, 403);
  const claims = c.get("claims");
  const b = await c.req.json().catch(() => ({}));
  const id = crypto.randomUUID();
  await c.env.DB.prepare(
    `INSERT INTO task_templates
       (id, family_id, title, estimated_minutes, tier, requires_evidence, evidence_type,
        max_per_day, allowed_weekdays)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`
  )
    .bind(
      id,
      claims.familyId,
      b.title ?? "Tarea",
      Number(b.estimatedMinutes ?? 30),
      b.tier ?? "routine",
      b.requiresEvidence ? 1 : 0,
      b.evidenceType ?? "none",
      Number(b.maxPerDay ?? 0),
      typeof b.allowedWeekdays === "string" ? b.allowedWeekdays : ""
    )
    .run();
  return c.json({ id });
});

app.put("/templates/:id", async (c) => {
  if (!isParentOrTutor(c)) return c.json({ error: "Solo padre/tutor" }, 403);
  const claims = c.get("claims");
  const b = await c.req.json().catch(() => ({}));
  await c.env.DB.prepare(
    `UPDATE task_templates
       SET title = ?, estimated_minutes = ?, tier = ?, requires_evidence = ?, evidence_type = ?,
           max_per_day = ?, allowed_weekdays = ?
     WHERE family_id = ? AND id = ?`
  )
    .bind(
      b.title ?? "Tarea",
      Number(b.estimatedMinutes ?? 30),
      b.tier ?? "routine",
      b.requiresEvidence ? 1 : 0,
      b.evidenceType ?? "none",
      Number(b.maxPerDay ?? 0),
      typeof b.allowedWeekdays === "string" ? b.allowedWeekdays : "",
      claims.familyId,
      c.req.param("id")
    )
    .run();
  return c.json({ ok: true });
});

app.post("/conductHold", async (c) => {
  if (!isParentOrTutor(c)) return c.json({ error: "Solo padre/tutor" }, 403);
  const claims = c.get("claims");
  const b = await c.req.json().catch(() => ({}));
  const childUid = b.childUid as string;
  const active = !!b.active;
  let until: number | null = null;
  if (active) {
    const now = new Date();
    until = new Date(now.getFullYear(), now.getMonth(), now.getDate(), 23, 59, 59).getTime();
  }
  await c.env.DB.prepare(
    "UPDATE members SET conduct_hold_until = ? WHERE family_id = ? AND uid = ?"
  )
    .bind(until, claims.familyId, childUid)
    .run();
  return c.json({ ok: true });
});

// ---- Canjes con aprobación -------------------------------------------------

app.get("/family/settings", async (c) => {
  const fam = await c.env.DB.prepare(
    "SELECT redemptions_need_approval FROM families WHERE id = ?"
  )
    .bind(c.get("claims").familyId)
    .first<{ redemptions_need_approval: number }>();
  return c.json({ redemptionsNeedApproval: (fam?.redemptions_need_approval ?? 0) === 1 });
});

app.post("/family/settings", async (c) => {
  if (!isParentOrTutor(c)) return c.json({ error: "Solo padre/tutor" }, 403);
  const b = await c.req.json().catch(() => ({}));
  await c.env.DB.prepare(
    "UPDATE families SET redemptions_need_approval = ? WHERE id = ?"
  )
    .bind(b.redemptionsNeedApproval ? 1 : 0, c.get("claims").familyId)
    .run();
  return c.json({ ok: true });
});

app.get("/redemptions/pending", async (c) => {
  if (!isParentOrTutor(c)) return c.json({ error: "Solo padre/tutor" }, 403);
  const fam = c.get("claims").familyId;
  const { results } = await c.env.DB.prepare(
    `SELECT r.id, r.child_uid, r.minutes, r.created_at, m.display_name
     FROM redemptions r
     LEFT JOIN members m ON m.family_id = r.family_id AND m.uid = r.child_uid
     WHERE r.family_id = ? AND r.status = 'pending' ORDER BY r.created_at`
  )
    .bind(fam)
    .all();
  return c.json(results ?? []);
});

app.post("/redemptions/:id/approve", async (c) => {
  if (!isParentOrTutor(c)) return c.json({ error: "Solo padre/tutor" }, 403);
  const claims = c.get("claims");
  const req = await c.env.DB.prepare(
    "SELECT child_uid, minutes, status FROM redemptions WHERE family_id = ? AND id = ?"
  )
    .bind(claims.familyId, c.req.param("id"))
    .first<{ child_uid: string; minutes: number; status: string }>();
  if (!req) return c.json({ error: "Solicitud no existe" }, 404);
  if (req.status !== "pending") return c.json({ error: "Ya resuelta" }, 409);

  // El padre aprueba a cualquier hora: la ventana ya limita cuándo el niño pide/juega.
  const result = await performSpend(c.env, claims.familyId, req.child_uid, req.minutes, {
    enforceWindow: false,
  });
  if (!result.ok) {
    return c.json({ error: result.error, reason: result.reason }, result.status);
  }
  await c.env.DB.prepare(
    "UPDATE redemptions SET status = 'approved', decided_at = ?, decided_by = ? WHERE id = ?"
  )
    .bind(Date.now(), claims.uid, c.req.param("id"))
    .run();
  return c.json({ minutes: req.minutes, balance: result.balance });
});

app.post("/redemptions/:id/reject", async (c) => {
  if (!isParentOrTutor(c)) return c.json({ error: "Solo padre/tutor" }, 403);
  const claims = c.get("claims");
  await c.env.DB.prepare(
    `UPDATE redemptions SET status = 'rejected', decided_at = ?, decided_by = ?
     WHERE family_id = ? AND id = ? AND status = 'pending'`
  )
    .bind(Date.now(), claims.uid, claims.familyId, c.req.param("id"))
    .run();
  return c.json({ ok: true });
});

// ---- Evidencia (foto) ------------------------------------------------------

app.post("/evidence", async (c) => {
  const bytes = await c.req.arrayBuffer();
  if (bytes.byteLength === 0) return c.json({ error: "Sin imagen" }, 400);
  if (bytes.byteLength > 5 * 1024 * 1024) return c.json({ error: "Imagen muy grande" }, 413);
  const hash = await sha256Hex(bytes);
  const fam = c.get("claims").familyId;
  const ct = c.req.header("Content-Type") ?? "image/jpeg";
  await c.env.EVIDENCE.put(`${fam}/${hash}`, bytes, { metadata: { contentType: ct } });
  return c.json({ hash });
});

app.get("/evidence/:hash", async (c) => {
  const fam = c.get("claims").familyId;
  const obj = await c.env.EVIDENCE.getWithMetadata<{ contentType: string }>(
    `${fam}/${c.req.param("hash")}`,
    { type: "arrayBuffer" }
  );
  if (!obj.value) return c.json({ error: "No existe" }, 404);
  return new Response(obj.value, {
    headers: { "Content-Type": obj.metadata?.contentType ?? "image/jpeg" },
  });
});

export default app;
