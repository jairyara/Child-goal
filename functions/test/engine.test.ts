// Tests espejo del motor económico (paridad con test/economy/economy_engine_test.dart).
import { describe, expect, it } from "vitest";

import { DEFAULT_CONFIG } from "../src/economy/config";
import {
  computeEarnedPoints,
  computeStreakDays,
  evaluateApproval,
  evaluateSpend,
  RejectReason,
} from "../src/economy/engine";
import { LedgerEntry, TaskInstance, TaskTemplate } from "../src/economy/models";

// 2026-06-15 = lunes (dentro de ventana L–V 17:00–19:30).
const monday1600 = new Date(2026, 5, 15, 16, 0);
const monday1700 = new Date(2026, 5, 15, 17, 0);
const monday1730 = new Date(2026, 5, 15, 17, 30);
const monday1800 = new Date(2026, 5, 15, 18, 0);
const monday2100 = new Date(2026, 5, 15, 21, 0);

const routine: TaskTemplate = {
  id: "tpl-routine",
  title: "Tender la cama",
  estimatedMinutes: 60,
  tier: "routine",
  requiresEvidence: false,
  evidenceType: "none",
};
const cognitiveHigh: TaskTemplate = {
  id: "tpl-cog",
  title: "Lectura + debate",
  estimatedMinutes: 60,
  tier: "cognitiveHigh",
  requiresEvidence: false,
  evidenceType: "none",
};
const photoTask: TaskTemplate = {
  id: "tpl-photo",
  title: "Lavar la loza",
  estimatedMinutes: 30,
  tier: "maintenance",
  requiresEvidence: true,
  evidenceType: "photoBeforeAfter",
};

function inst(id: string, templateId: string, evidence?: TaskInstance["evidence"]): TaskInstance {
  return { id, templateId, evidence };
}

function earn(points: number, at: Date, extra: Partial<LedgerEntry> = {}): LedgerEntry {
  return { id: `e-${at.getTime()}-${points}`, type: "earn", points, at, sourceId: "seed", ...extra };
}

describe("computeEarnedPoints", () => {
  const c = DEFAULT_CONFIG;
  it("M=1 calidad ok respeta el ancla 2:1", () => {
    expect(computeEarnedPoints(c, routine, "ok", 0, 0)).toBe(300);
  });
  it("M=2 calidad ok da 1:1 y queda en el tope por tarea", () => {
    expect(computeEarnedPoints(c, cognitiveHigh, "ok", 0, 0)).toBe(600);
  });
  it("el tope por tarea recorta una mega-tarea", () => {
    const big: TaskTemplate = { ...cognitiveHigh, estimatedMinutes: 120 };
    expect(computeEarnedPoints(c, big, "ok", 0, 0)).toBe(600);
  });
  it("calidad pobre reduce a la mitad", () => {
    expect(computeEarnedPoints(c, routine, "poor", 0, 0)).toBe(150);
  });
  it("bonus de racha +5%/día tope +25%", () => {
    expect(computeEarnedPoints(c, routine, "ok", 5, 0)).toBe(375);
    expect(computeEarnedPoints(c, routine, "ok", 10, 0)).toBe(375);
  });
  it("rendimientos decrecientes por repetición", () => {
    expect(computeEarnedPoints(c, routine, "ok", 0, 0)).toBe(300);
    expect(computeEarnedPoints(c, routine, "ok", 0, 1)).toBe(150);
    expect(computeEarnedPoints(c, routine, "ok", 0, 2)).toBe(75);
    expect(computeEarnedPoints(c, routine, "ok", 0, 3)).toBe(0);
  });
});

describe("evaluateApproval", () => {
  const base = { config: DEFAULT_CONFIG, quality: "ok" as const, streakDays: 0 };

  it("el niño NO puede aprobar", () => {
    const r = evaluateApproval({
      ...base,
      ledger: [],
      actorRole: "child",
      instance: inst("i1", routine.id),
      template: routine,
      now: monday1700,
    });
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.reason).toBe(RejectReason.notAuthorized);
  });

  it("el padre aprueba y otorga 300", () => {
    const r = evaluateApproval({
      ...base,
      ledger: [],
      actorRole: "parent",
      instance: inst("i1", routine.id),
      template: routine,
      now: monday1700,
    });
    expect(r.ok).toBe(true);
    if (r.ok) expect(r.value.granted).toBe(300);
  });

  it("idempotencia: instancia ya aprobada se rechaza", () => {
    const ledger = [earn(300, monday1700, { sourceId: "i1" })];
    const r = evaluateApproval({
      ...base,
      ledger,
      actorRole: "parent",
      instance: inst("i1", routine.id),
      template: routine,
      now: monday1730,
    });
    if (!r.ok) expect(r.reason).toBe(RejectReason.alreadyApproved);
    else throw new Error("debería rechazar");
  });

  it("rechaza si falta evidencia requerida", () => {
    const r = evaluateApproval({
      ...base,
      ledger: [],
      actorRole: "parent",
      instance: inst("i1", photoTask.id),
      template: photoTask,
      now: monday1700,
    });
    if (!r.ok) expect(r.reason).toBe(RejectReason.missingEvidence);
    else throw new Error("debería rechazar");
  });

  it("rechaza reúso del mismo hash de foto", () => {
    const ledger = [earn(150, monday1700, { sourceId: "x", evidenceHash: "abc" })];
    const r = evaluateApproval({
      ...base,
      ledger,
      actorRole: "parent",
      instance: inst("i2", photoTask.id, {
        type: "photoBeforeAfter",
        hash: "abc",
        capturedAt: monday1730,
      }),
      template: photoTask,
      now: monday1730,
    });
    if (!r.ok) expect(r.reason).toBe(RejectReason.duplicateEvidence);
    else throw new Error("debería rechazar");
  });

  it("tope de billetera recorta el exceso", () => {
    const r = evaluateApproval({
      ...base,
      config: { ...DEFAULT_CONFIG, walletCapPoints: 500 },
      ledger: [],
      actorRole: "parent",
      instance: inst("i1", cognitiveHigh.id),
      template: cognitiveHigh,
      now: monday1700,
    });
    expect(r.ok).toBe(true);
    if (r.ok) {
      expect(r.value.requested).toBe(600);
      expect(r.value.granted).toBe(500);
      expect(r.value.walletCapped).toBe(true);
    }
  });

  it("repetición agotada el mismo día se rechaza", () => {
    const ledger = [
      earn(300, monday1700, { templateId: routine.id }),
      earn(150, monday1700, { templateId: routine.id }),
      earn(75, monday1700, { templateId: routine.id }),
    ];
    const r = evaluateApproval({
      ...base,
      ledger,
      actorRole: "parent",
      instance: inst("i4", routine.id),
      template: routine,
      now: monday1730,
    });
    if (!r.ok) expect(r.reason).toBe(RejectReason.repetitionExhausted);
    else throw new Error("debería rechazar");
  });

  it("rechaza rollback de reloj", () => {
    const ledger = [earn(300, monday1800, { sourceId: "z" })];
    const r = evaluateApproval({
      ...base,
      ledger,
      actorRole: "parent",
      instance: inst("i9", routine.id),
      template: routine,
      now: monday1700,
    });
    if (!r.ok) expect(r.reason).toBe(RejectReason.clockRollback);
    else throw new Error("debería rechazar");
  });
});

describe("computeStreakDays", () => {
  const sun = new Date(2026, 5, 14, 18, 0); // domingo (ayer)
  const sat = new Date(2026, 5, 13, 18, 0);
  const fri = new Date(2026, 5, 12, 18, 0);

  it("sin ganancias previas la racha es 0", () => {
    expect(computeStreakDays([], monday1800)).toBe(0);
  });
  it("días consecutivos previos suman racha", () => {
    expect(computeStreakDays([earn(300, sun), earn(300, sat)], monday1800)).toBe(2);
  });
  it("un hueco corta la racha", () => {
    expect(computeStreakDays([earn(300, fri)], monday1800)).toBe(0);
  });
});

describe("evaluateSpend", () => {
  const rich = () => [earn(1080, monday1600)];
  const base = { config: DEFAULT_CONFIG, conductHoldActive: false };

  it("gasta dentro de la ventana", () => {
    const r = evaluateSpend({ ...base, ledger: rich(), minutes: 30, now: monday1800 });
    expect(r.ok).toBe(true);
    if (r.ok) expect(r.value.cost).toBe(300);
  });

  it("rechaza fuera de la ventana horaria", () => {
    const r = evaluateSpend({ ...base, ledger: rich(), minutes: 30, now: monday2100 });
    if (!r.ok) expect(r.reason).toBe(RejectReason.outsideTimeWindow);
    else throw new Error("debería rechazar");
  });

  it("rechaza al exceder el tope diario (90 min)", () => {
    const ledger = [
      earn(1080, monday1600),
      { id: "s1", type: "spend" as const, points: -600, at: monday1700, sourceId: "s1", gameMinutes: 60 },
    ];
    const r = evaluateSpend({ ...base, ledger, minutes: 40, now: monday1730 });
    if (!r.ok) expect(r.reason).toBe(RejectReason.dailySpendCapExceeded);
    else throw new Error("debería rechazar");
  });

  it("rechaza con saldo insuficiente", () => {
    const r = evaluateSpend({ ...base, ledger: [], minutes: 10, now: monday1800 });
    if (!r.ok) expect(r.reason).toBe(RejectReason.insufficientBalance);
    else throw new Error("debería rechazar");
  });

  it("rechaza con conduct hold activo", () => {
    const r = evaluateSpend({
      ...base,
      conductHoldActive: true,
      ledger: rich(),
      minutes: 10,
      now: monday1800,
    });
    if (!r.ok) expect(r.reason).toBe(RejectReason.conductHold);
    else throw new Error("debería rechazar");
  });

  it("rechaza minutos no positivos", () => {
    const r = evaluateSpend({ ...base, ledger: rich(), minutes: 0, now: monday1800 });
    if (!r.ok) expect(r.reason).toBe(RejectReason.invalidAmount);
    else throw new Error("debería rechazar");
  });
});
