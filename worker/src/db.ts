// Helpers de acceso a D1. El ledger es la fuente de verdad; el saldo se deriva.

import { LedgerEntry } from "./economy/models";

export interface Env {
  DB: D1Database;
  EVIDENCE: KVNamespace;
  JWT_SECRET: string;
  /** "false" desactiva la ventana horaria (modo pruebas). */
  ENFORCE_TIME_WINDOWS?: string;
  /** Zona horaria IANA de la familia (p.ej. "America/Lima"). */
  FAMILY_TZ?: string;
  /** Minutos de espera entre solicitudes de canje de un niño. "0" lo desactiva. */
  REDEMPTION_COOLDOWN_MIN?: string;
}

interface LedgerRow {
  id: string;
  type: string;
  points: number;
  at: number;
  source_id: string;
  template_id: string | null;
  game_minutes: number | null;
  evidence_hash: string | null;
  note: string | null;
}

function rowToEntry(r: LedgerRow): LedgerEntry {
  return {
    id: r.id,
    type: r.type as LedgerEntry["type"],
    points: r.points,
    at: new Date(r.at),
    sourceId: r.source_id,
    templateId: r.template_id ?? undefined,
    gameMinutes: r.game_minutes ?? undefined,
    evidenceHash: r.evidence_hash ?? undefined,
    note: r.note ?? undefined,
  };
}

/** Carga el ledger completo de un niño (a escala familiar es pequeño). */
export async function loadLedger(
  env: Env,
  familyId: string,
  childUid: string
): Promise<LedgerEntry[]> {
  const { results } = await env.DB.prepare(
    "SELECT * FROM ledger_entries WHERE family_id = ? AND child_uid = ?"
  )
    .bind(familyId, childUid)
    .all<LedgerRow>();
  return (results ?? []).map(rowToEntry);
}
