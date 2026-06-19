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
  repetitionFactors: number[];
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
  repetitionFactors: [1.0, 0.5, 0.25],
  decayEnabled: false,
  allowedWindows: DEFAULT_WINDOWS,
};

export function streakMultiplier(config: EconomyConfig, streakDays: number): number {
  const days = Math.max(0, Math.min(streakDays, config.streakBonusMaxDays));
  return 1.0 + days * config.streakBonusPerDay;
}

export function repetitionFactor(config: EconomyConfig, repetitionIndex: number): number {
  if (repetitionIndex < 0) return 0.0;
  if (repetitionIndex < config.repetitionFactors.length) {
    return config.repetitionFactors[repetitionIndex];
  }
  return 0.0;
}

// weekday 1..7 (lunes..domingo) a partir de un Date local.
export function weekdayOf(d: Date): number {
  const js = d.getDay(); // 0 = domingo
  return js === 0 ? 7 : js;
}

export function minuteOfDay(d: Date): number {
  return d.getHours() * 60 + d.getMinutes();
}

export function withinAllowedWindow(config: EconomyConfig, now: Date): boolean {
  const wd = weekdayOf(now);
  const mod = minuteOfDay(now);
  return config.allowedWindows.some(
    (w) => w.weekdays.includes(wd) && mod >= w.startMinuteOfDay && mod < w.endMinuteOfDay
  );
}
