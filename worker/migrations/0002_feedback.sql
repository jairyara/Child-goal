-- Detalle de la aprobación en el ledger: calidad aplicada, retroalimentación
-- del padre y título de la tarea (para el historial sin joins).
ALTER TABLE ledger_entries ADD COLUMN quality TEXT;
ALTER TABLE ledger_entries ADD COLUMN feedback TEXT;
ALTER TABLE ledger_entries ADD COLUMN title TEXT;
