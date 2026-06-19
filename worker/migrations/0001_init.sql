-- Esquema inicial de child_goal en D1 (SQLite). Fechas en epoch ms.

CREATE TABLE families (
  id TEXT PRIMARY KEY,
  name TEXT,
  created_at INTEGER
);

CREATE TABLE members (
  family_id TEXT NOT NULL,
  uid TEXT NOT NULL,
  role TEXT NOT NULL,
  display_name TEXT,
  conduct_hold_until INTEGER,
  PRIMARY KEY (family_id, uid)
);

-- Hashes de PIN. Nunca legible por el cliente (solo el Worker la consulta).
CREATE TABLE secrets (
  family_id TEXT NOT NULL,
  profile_id TEXT NOT NULL,
  uid TEXT NOT NULL,
  role TEXT NOT NULL,
  salt TEXT NOT NULL,
  hash TEXT NOT NULL,
  failed_attempts INTEGER DEFAULT 0,
  locked_until INTEGER,
  PRIMARY KEY (family_id, profile_id)
);

CREATE TABLE task_templates (
  id TEXT PRIMARY KEY,
  family_id TEXT NOT NULL,
  title TEXT NOT NULL,
  estimated_minutes INTEGER NOT NULL,
  tier TEXT NOT NULL,
  requires_evidence INTEGER NOT NULL DEFAULT 0,
  evidence_type TEXT NOT NULL DEFAULT 'none'
);

CREATE TABLE task_instances (
  id TEXT PRIMARY KEY,
  family_id TEXT NOT NULL,
  template_id TEXT NOT NULL,
  child_uid TEXT NOT NULL,
  title TEXT,
  estimated_minutes INTEGER,
  tier TEXT,
  status TEXT NOT NULL,
  evidence_type TEXT,
  evidence_hash TEXT,
  evidence_captured_at INTEGER,
  created_at INTEGER,
  approved_at INTEGER,
  approved_by TEXT
);

-- Ledger append-only: la fuente de verdad. El saldo se deriva de aquí.
CREATE TABLE ledger_entries (
  id TEXT PRIMARY KEY,
  family_id TEXT NOT NULL,
  child_uid TEXT NOT NULL,
  type TEXT NOT NULL,
  points INTEGER NOT NULL,
  at INTEGER NOT NULL,
  source_id TEXT NOT NULL,
  template_id TEXT,
  game_minutes INTEGER,
  evidence_hash TEXT,
  note TEXT
);

CREATE INDEX idx_ledger_child ON ledger_entries (family_id, child_uid, at);
CREATE INDEX idx_instances_status ON task_instances (family_id, status, created_at);

-- Caché de saldo (solo el Worker la escribe).
CREATE TABLE wallets (
  family_id TEXT NOT NULL,
  child_uid TEXT NOT NULL,
  balance INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER,
  PRIMARY KEY (family_id, child_uid)
);
