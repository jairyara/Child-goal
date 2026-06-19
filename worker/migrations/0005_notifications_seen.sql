-- Marca de "visto hasta" para limpiar novedades de la vista del niño.
ALTER TABLE members ADD COLUMN notifications_seen_at INTEGER NOT NULL DEFAULT 0;
