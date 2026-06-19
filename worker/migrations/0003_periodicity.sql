-- Periodicidad de tareas: cuántas veces por día y en qué días aplica.
-- max_per_day: 0 = sin límite. allowed_weekdays: CSV de 1-7 (lun-dom); '' = todos.
ALTER TABLE task_templates ADD COLUMN max_per_day INTEGER NOT NULL DEFAULT 0;
ALTER TABLE task_templates ADD COLUMN allowed_weekdays TEXT NOT NULL DEFAULT '';
