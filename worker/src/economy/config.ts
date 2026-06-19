// Configuración de la economía (puerto de lib/economy/economy_config.dart).

export interface TimeWindow {
  weekdays: number[]; // 1 = lunes .. 7 = domingo
  startMinuteOfDay: number;
  endMinuteOfDay: number;
}

export interface EconomyConfig {
  basePointsPerEffortMinute: number;
  pointsPerGameMinute: number;
  perTaskCapPoints: number;
  walletCapPoints: number;
  dailySpendCapMinutes: number;
  streakBonusPerDay: number;
  streakBonusMaxDays: number;
  /** Tope por defecto de veces/día para tareas sin máximo propio. */
  defaultMaxPerDay: number;
  decayEnabled: boolean;
  allowedWindows: TimeWindow[];
}

export const DEFAULT_WINDOWS: TimeWindow[] = [
  // Lunes a viernes 17:00–19:30
  { weekdays: [1, 2, 3, 4, 5], startMinuteOfDay: 17 * 60, endMinuteOfDay: 19 * 60 + 30 },
  // Fin de semana 10:00–13:00
  { weekdays: [6, 7], startMinuteOfDay: 10 * 60, endMinuteOfDay: 13 * 60 },
  // Fin de semana 16:00–20:00
  { weekdays: [6, 7], startMinuteOfDay: 16 * 60, endMinuteOfDay: 20 * 60 },
];

export const DEFAULT_CONFIG: EconomyConfig = {
  basePointsPerEffortMinute: 5,
  pointsPerGameMinute: 10,
  perTaskCapPoints: 600,
  walletCapPoints: 1080,
  dailySpendCapMinutes: 90,
  streakBonusPerDay: 0.05,
  streakBonusMaxDays: 5,
  defaultMaxPerDay: 5,
  decayEnabled: false,
  allowedWindows: DEFAULT_WINDOWS,
};

export function streakMultiplier(config: EconomyConfig, streakDays: number): number {
  const days = Math.max(0, Math.min(streakDays, config.streakBonusMaxDays));
  return 1.0 + days * config.streakBonusPerDay;
}

// weekday 1..7 (lunes..domingo) a partir de un Date local.
export function weekdayOf(d: Date): number {
  const js = d.getDay(); // 0 = domingo
  return js === 0 ? 7 : js;
}

export function minuteOfDay(d: Date): number {
  return d.getHours() * 60 + d.getMinutes();
}

// Día de la semana (1..7) y minuto del día evaluados en una zona horaria IANA.
// El Worker corre en UTC; sin esto la ventana se compararía contra hora UTC y
// rechazaría aprobaciones válidas en horario local. Sin `timeZone` cae al
// comportamiento local del runtime (lo usan los tests).
export function localParts(d: Date, timeZone?: string): { weekday: number; minuteOfDay: number } {
  if (!timeZone) return { weekday: weekdayOf(d), minuteOfDay: minuteOfDay(d) };
  const dtf = new Intl.DateTimeFormat("en-US", {
    timeZone,
    weekday: "short",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  });
  const map: Record<string, number> = { Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6, Sun: 7 };
  let weekday = 1;
  let hour = 0;
  let minute = 0;
  for (const p of dtf.formatToParts(d)) {
    if (p.type === "weekday") weekday = map[p.value] ?? weekday;
    else if (p.type === "hour") hour = parseInt(p.value, 10) % 24; // "24" en medianoche → 0
    else if (p.type === "minute") minute = parseInt(p.value, 10);
  }
  return { weekday, minuteOfDay: hour * 60 + minute };
}

export function withinAllowedWindow(config: EconomyConfig, now: Date, timeZone?: string): boolean {
  const { weekday, minuteOfDay: mod } = localParts(now, timeZone);
  return config.allowedWindows.some(
    (w) => w.weekdays.includes(weekday) && mod >= w.startMinuteOfDay && mod < w.endMinuteOfDay
  );
}
