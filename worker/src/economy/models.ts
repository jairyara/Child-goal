// Modelos del motor económico (puerto TypeScript del dominio Dart de lib/economy).
// Mantener en paridad con lib/economy/models.dart — los tests espejo lo vigilan.

export type UserRole = "parent" | "tutor" | "child";

export type ComplexityTier =
  | "routine" // M=1.0
  | "maintenance" // M=1.25
  | "effortResponsibility" // M=1.5
  | "cognitiveMedium" // M=1.75
  | "cognitiveHigh"; // M=2.0

export const TIER_M: Record<ComplexityTier, number> = {
  routine: 1.0,
  maintenance: 1.25,
  effortResponsibility: 1.5,
  cognitiveMedium: 1.75,
  cognitiveHigh: 2.0,
};

export type QualityRating = "poor" | "ok" | "excellent";

// Fracción de lo que la tarea vale (Excelente = 100%), no un bono por encima.
// El mejor caso posible es 1:1 (M=2 + Excelente); Ok/Mal son recortes.
export const QUALITY_FACTOR: Record<QualityRating, number> = {
  poor: 0.3,
  ok: 0.75,
  excellent: 1.0,
};

export type EvidenceType =
  | "photoBeforeAfter"
  | "readingTimerSummary"
  | "debate"
  | "homeworkPhoto"
  | "none";

export interface Evidence {
  type: EvidenceType;
  hash?: string;
  capturedAt: Date;
}

export interface TaskTemplate {
  id: string;
  title: string;
  estimatedMinutes: number;
  tier: ComplexityTier;
  requiresEvidence: boolean;
  evidenceType: EvidenceType;
}

export interface TaskInstance {
  id: string;
  templateId: string;
  evidence?: Evidence;
}

export type LedgerEntryType = "earn" | "spend";

export interface LedgerEntry {
  id: string;
  type: LedgerEntryType;
  points: number; // earn > 0, spend < 0
  at: Date;
  sourceId: string;
  templateId?: string;
  gameMinutes?: number;
  evidenceHash?: string;
  note?: string;
}
