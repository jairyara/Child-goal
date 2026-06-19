// Motor económico autoritativo del servidor (puerto puro de EconomyEngine de
// lib/economy/economy_engine.dart). Opera sobre el ledger del niño (array) y
// devuelve una decisión; el caller (Cloud Function) hace la I/O en Firestore.
//
// Mantener en paridad con el motor Dart: los tests espejo (test/engine.test.ts)
// replican los mismos escenarios anti-trampa.

import {
  EconomyConfig,
  repetitionFactor,
  streakMultiplier,
  withinAllowedWindow,
} from "./config";
import {
  LedgerEntry,
  QUALITY_FACTOR,
  QualityRating,
  TIER_M,
  TaskInstance,
  TaskTemplate,
  UserRole,
} from "./models";

export enum RejectReason {
  notAuthorized = "notAuthorized",
  alreadyApproved = "alreadyApproved",
  missingEvidence = "missingEvidence",
  duplicateEvidence = "duplicateEvidence",
  clockRollback = "clockRollback",
  outsideTimeWindow = "outsideTimeWindow",
  dailySpendCapExceeded = "dailySpendCapExceeded",
  insufficientBalance = "insufficientBalance",
  conductHold = "conductHold",
  invalidAmount = "invalidAmount",
  repetitionExhausted = "repetitionExhausted",
}

export type EngineResult<T> =
  | { ok: true; value: T }
  | { ok: false; reason: RejectReason; message?: string };

const ok = <T>(value: T): EngineResult<T> => ({ ok: true, value });
const err = (reason: RejectReason, message?: string): EngineResult<never> => ({
  ok: false,
  reason,
  message,
});

// ---- Derivaciones del ledger (fuente de verdad) ----------------------------

export function balance(ledger: LedgerEntry[]): number {
  return ledger.reduce((sum, e) => sum + e.points, 0);
}

export function lastEventAt(ledger: LedgerEntry[]): Date | null {
  let latest: Date | null = null;
  for (const e of ledger) {
    if (latest === null || e.at.getTime() > latest.getTime()) latest = e.at;
  }
  return latest;
}

export function isInstanceApproved(ledger: LedgerEntry[], instanceId: string): boolean {
  return ledger.some((e) => e.type === "earn" && e.sourceId === instanceId);
}

export function isEvidenceUsed(ledger: LedgerEntry[], hash: string): boolean {
  return ledger.some((e) => e.evidenceHash === hash);
}

function sameDay(a: Date, b: Date): boolean {
  return (
    a.getFullYear() === b.getFullYear() &&
    a.getMonth() === b.getMonth() &&
    a.getDate() === b.getDate()
  );
}

export function repetitionCountToday(
  ledger: LedgerEntry[],
  templateId: string,
  day: Date
): number {
  return ledger.filter(
    (e) => e.type === "earn" && e.templateId === templateId && sameDay(e.at, day)
  ).length;
}

export function dailySpentMinutes(ledger: LedgerEntry[], day: Date): number {
  return ledger
    .filter((e) => e.type === "spend" && sameDay(e.at, day))
    .reduce((sum, e) => sum + (e.gameMinutes ?? 0), 0);
}

function dayKey(d: Date): string {
  return `${d.getFullYear()}-${d.getMonth()}-${d.getDate()}`;
}

/**
 * Racha de días consecutivos (anteriores a hoy) con al menos una tarea ganada.
 * Se calcula SIEMPRE en el servidor a partir del ledger: el cliente nunca la
 * envía (sería falseable).
 */
export function computeStreakDays(ledger: LedgerEntry[], now: Date): number {
  const days = new Set(
    ledger.filter((e) => e.type === "earn").map((e) => dayKey(e.at))
  );
  let streak = 0;
  const cursor = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  cursor.setDate(cursor.getDate() - 1); // empezar por ayer
  while (days.has(dayKey(cursor))) {
    streak++;
    cursor.setDate(cursor.getDate() - 1);
  }
  return streak;
}

// ---- Cálculo de puntos -----------------------------------------------------

export function computeEarnedPoints(
  config: EconomyConfig,
  template: TaskTemplate,
  quality: QualityRating,
  streakDays: number,
  repetitionIndex: number
): number {
  const repFactor = repetitionFactor(config, repetitionIndex);
  if (repFactor === 0.0) return 0;

  const raw =
    template.estimatedMinutes *
    config.basePointsPerEffortMinute *
    TIER_M[template.tier] *
    QUALITY_FACTOR[quality] *
    repFactor *
    streakMultiplier(config, streakDays);

  const points = Math.round(raw);
  return points > config.perTaskCapPoints ? config.perTaskCapPoints : points;
}

function checkClock(ledger: LedgerEntry[], now: Date): RejectReason | null {
  const last = lastEventAt(ledger);
  if (last !== null && now.getTime() < last.getTime()) return RejectReason.clockRollback;
  return null;
}

// ---- Decisiones ------------------------------------------------------------

export interface ApprovalInput {
  config: EconomyConfig;
  ledger: LedgerEntry[];
  actorRole: UserRole;
  instance: TaskInstance;
  template: TaskTemplate;
  quality: QualityRating;
  streakDays: number;
  now: Date;
}

export interface ApprovalOutcome {
  requested: number;
  granted: number;
  evidenceHash?: string;
  walletCapped: boolean;
  note?: string;
}

export function evaluateApproval(input: ApprovalInput): EngineResult<ApprovalOutcome> {
  const { config, ledger, actorRole, instance, template, quality, streakDays, now } =
    input;

  if (actorRole !== "parent" && actorRole !== "tutor") {
    return err(RejectReason.notAuthorized, "Solo padre/tutor puede aprobar");
  }
  const rollback = checkClock(ledger, now);
  if (rollback) return err(rollback);

  if (isInstanceApproved(ledger, instance.id)) {
    return err(RejectReason.alreadyApproved, "Instancia ya aprobada");
  }

  let evidenceHash: string | undefined;
  if (template.requiresEvidence) {
    const ev = instance.evidence;
    if (!ev || !ev.hash || ev.type !== template.evidenceType) {
      return err(RejectReason.missingEvidence, "Falta evidencia válida");
    }
    if (isEvidenceUsed(ledger, ev.hash)) {
      return err(RejectReason.duplicateEvidence, "Evidencia ya usada");
    }
    evidenceHash = ev.hash;
  }

  const repetitionIndex = repetitionCountToday(ledger, template.id, now);
  const requested = computeEarnedPoints(config, template, quality, streakDays, repetitionIndex);
  if (requested === 0) {
    return err(RejectReason.repetitionExhausted, "Tarea repetida demasiadas veces hoy");
  }

  // Tope de billetera: el exceso se pierde al ganar, no se confisca después.
  const room = config.walletCapPoints - balance(ledger);
  const granted = requested > room ? (room > 0 ? room : 0) : requested;

  return ok({
    requested,
    granted,
    evidenceHash,
    walletCapped: granted < requested,
    note: granted < requested ? "Recortado por tope de billetera" : undefined,
  });
}

export interface SpendInput {
  config: EconomyConfig;
  ledger: LedgerEntry[];
  minutes: number;
  now: Date;
  conductHoldActive: boolean;
}

export interface SpendOutcome {
  minutes: number;
  cost: number;
}

export function evaluateSpend(input: SpendInput): EngineResult<SpendOutcome> {
  const { config, ledger, minutes, now, conductHoldActive } = input;

  if (minutes <= 0) return err(RejectReason.invalidAmount, "Minutos debe ser > 0");

  const rollback = checkClock(ledger, now);
  if (rollback) return err(rollback);

  if (conductHoldActive) return err(RejectReason.conductHold, "Gasto pausado por conducta");

  if (!withinAllowedWindow(config, now)) {
    return err(RejectReason.outsideTimeWindow, "Fuera de la ventana horaria");
  }
  if (dailySpentMinutes(ledger, now) + minutes > config.dailySpendCapMinutes) {
    return err(RejectReason.dailySpendCapExceeded, "Excede el tope de juego diario");
  }
  const cost = minutes * config.pointsPerGameMinute;
  if (cost > balance(ledger)) {
    return err(RejectReason.insufficientBalance, "Saldo insuficiente");
  }

  return ok({ minutes, cost });
}
