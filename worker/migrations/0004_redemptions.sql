-- Canjes con aprobación: interruptor por familia + cola de solicitudes.
ALTER TABLE families ADD COLUMN redemptions_need_approval INTEGER NOT NULL DEFAULT 0;

CREATE TABLE redemptions (
  id TEXT PRIMARY KEY,
  family_id TEXT NOT NULL,
  child_uid TEXT NOT NULL,
  minutes INTEGER NOT NULL,
  status TEXT NOT NULL,          -- pending | approved | rejected
  created_at INTEGER,
  decided_at INTEGER,
  decided_by TEXT
);

CREATE INDEX idx_redemptions_status ON redemptions (family_id, status, created_at);
