/// Configuración de la economía. Todos los topes son configurables; los valores
/// por defecto son el punto de partida acordado y se calibran después.
library;

/// Una ventana horaria permitida para gastar tiempo de juego. Se valida contra
/// la hora de servidor para que cambiar el reloj del dispositivo no la burle.
class TimeWindow {
  const TimeWindow({
    required this.weekdays,
    required this.startMinuteOfDay,
    required this.endMinuteOfDay,
  });

  /// Días en que aplica (1 = lunes .. 7 = domingo, según DateTime.weekday).
  final Set<int> weekdays;

  /// Inicio/fin en minutos desde medianoche (p.ej. 17:00 = 1020).
  final int startMinuteOfDay;
  final int endMinuteOfDay;

  bool contains(DateTime t) {
    if (!weekdays.contains(t.weekday)) return false;
    final minuteOfDay = t.hour * 60 + t.minute;
    return minuteOfDay >= startMinuteOfDay && minuteOfDay < endMinuteOfDay;
  }

  static int hm(int hour, int minute) => hour * 60 + minute;
}

class EconomyConfig {
  const EconomyConfig({
    this.basePointsPerEffortMinute = 5,
    this.pointsPerGameMinute = 10,
    this.perTaskCapPoints = 600,
    this.walletCapPoints = 1080,
    this.dailySpendCapMinutes = 90,
    this.streakBonusPerDay = 0.05,
    this.streakBonusMaxDays = 5,
    this.defaultMaxPerDay = 5,
    this.decayEnabled = false,
    this.allowedWindows = defaultWindows,
  });

  /// Ganancia base: 1 min de esfuerzo = 5 puntos.
  final int basePointsPerEffortMinute;

  /// Costo: 1 min de juego = 10 puntos.
  final int pointsPerGameMinute;

  /// Tope de puntos que puede otorgar una sola tarea (evita que una mega-tarea
  /// inunde la billetera).
  final int perTaskCapPoints;

  /// Tope de saldo acumulable (anti-atesoramiento). El exceso se pierde al
  /// ganar, no se confisca después.
  final int walletCapPoints;

  /// Tope maestro de juego por día (en minutos).
  final int dailySpendCapMinutes;

  /// Bonus de racha por día consecutivo y tope de días que cuentan.
  final double streakBonusPerDay;
  final int streakBonusMaxDays;

  /// Tope por defecto de veces/día para tareas sin máximo propio.
  final int defaultMaxPerDay;

  /// Decaimiento semanal. Apagado por defecto: el tope de billetera ya cubre el
  /// anti-atesoramiento sin la sensación tóxica de confiscar lo ganado.
  final bool decayEnabled;

  /// Ventanas en las que se permite gastar tiempo de juego.
  final List<TimeWindow> allowedWindows;

  /// Multiplicador de racha acotado: +5%/día, tope +25% al 5º día.
  double streakMultiplier(int streakDays) {
    final days = streakDays.clamp(0, streakBonusMaxDays);
    return 1.0 + days * streakBonusPerDay;
  }

  static const List<TimeWindow> defaultWindows = [
    // Lunes a viernes 17:00–19:30.
    TimeWindow(
      weekdays: {1, 2, 3, 4, 5},
      startMinuteOfDay: 17 * 60,
      endMinuteOfDay: 19 * 60 + 30,
    ),
    // Fin de semana 10:00–13:00.
    TimeWindow(
      weekdays: {6, 7},
      startMinuteOfDay: 10 * 60,
      endMinuteOfDay: 13 * 60,
    ),
    // Fin de semana 16:00–20:00.
    TimeWindow(
      weekdays: {6, 7},
      startMinuteOfDay: 16 * 60,
      endMinuteOfDay: 20 * 60,
    ),
  ];
}
