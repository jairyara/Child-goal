/// Motor económico server-authoritative.
///
/// Es la única autoridad sobre los puntos. Todo el estado (saldo, idempotencia,
/// reúso de evidencia, hora del último evento) se DERIVA del ledger append-only,
/// nunca de campos mutables. Está pensado para ejecutarse del lado servidor; los
/// clientes solo muestran lo que el motor decide.
library;

import 'economy_config.dart';
import 'models.dart';

/// Motivo por el que una acción fue rechazada.
enum RejectReason {
  notAuthorized,
  alreadyApproved,
  missingEvidence,
  duplicateEvidence,
  clockRollback,
  outsideTimeWindow,
  dailySpendCapExceeded,
  insufficientBalance,
  conductHold,
  invalidAmount,
}

/// Resultado de una operación del motor: éxito con valor, o rechazo con motivo.
class EngineResult<T> {
  const EngineResult.ok(T this.value)
      : reason = null,
        message = null;
  const EngineResult.err(RejectReason this.reason, [this.message])
      : value = null;

  final T? value;
  final RejectReason? reason;
  final String? message;

  bool get ok => reason == null;
}

/// Resultado de aprobar una tarea: el asiento creado y cuántos puntos se
/// pidieron vs. se otorgaron (el tope de billetera puede recortar).
class EarnOutcome {
  const EarnOutcome({
    required this.entry,
    required this.requestedPoints,
    required this.grantedPoints,
  });

  final LedgerEntry entry;
  final int requestedPoints;
  final int grantedPoints;

  bool get walletCapped => grantedPoints < requestedPoints;
}

class EconomyEngine {
  EconomyEngine({
    EconomyConfig? config,
    List<LedgerEntry>? initialLedger,
  })  : config = config ?? const EconomyConfig(),
        _ledger = List<LedgerEntry>.from(initialLedger ?? const []);

  final EconomyConfig config;
  final List<LedgerEntry> _ledger;

  /// Vista inmutable del ledger.
  List<LedgerEntry> get ledger => List.unmodifiable(_ledger);

  /// Saldo actual: suma de todos los asientos. Nunca un campo editable.
  int get balance => _ledger.fold(0, (sum, e) => sum + e.points);

  /// Hora del último evento registrado (ancla para detectar rollback de reloj).
  DateTime? get lastEventAt {
    DateTime? latest;
    for (final e in _ledger) {
      if (latest == null || e.at.isAfter(latest)) latest = e.at;
    }
    return latest;
  }

  /// ¿Esta instancia ya fue aprobada? (idempotencia, derivada del ledger).
  bool isInstanceApproved(String instanceId) => _ledger.any(
        (e) => e.type == LedgerEntryType.earn && e.sourceId == instanceId,
      );

  /// ¿Este hash de evidencia ya se consumió? (anti-reúso de fotos).
  bool isEvidenceUsed(String hash) =>
      _ledger.any((e) => e.evidenceHash == hash);

  /// Minutos de juego ya gastados en el día de [day].
  int dailySpentMinutes(DateTime day) => _ledger
      .where((e) => e.type == LedgerEntryType.spend && _sameDay(e.at, day))
      .fold(0, (sum, e) => sum + (e.gameMinutes ?? 0));

  /// Racha de días consecutivos (anteriores a hoy) con al menos una ganancia.
  /// Se calcula desde el ledger; el cliente nunca la envía.
  int computeStreakDays(DateTime now) {
    final days = _ledger
        .where((e) => e.type == LedgerEntryType.earn)
        .map((e) => _dayKey(e.at))
        .toSet();
    var streak = 0;
    var cursor = DateTime(now.year, now.month, now.day)
        .subtract(const Duration(days: 1)); // empezar por ayer
    while (days.contains(_dayKey(cursor))) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  static String _dayKey(DateTime d) => '${d.year}-${d.month}-${d.day}';

  /// Cálculo puro de puntos ganados, aplicando complejidad, calidad, bonus de
  /// racha y tope por tarea.
  int computeEarnedPoints({
    required TaskTemplate template,
    required QualityRating quality,
    required int streakDays,
  }) {
    final raw = template.estimatedMinutes *
        config.basePointsPerEffortMinute *
        template.tier.m *
        quality.factor *
        config.streakMultiplier(streakDays);

    final points = raw.round();
    return points > config.perTaskCapPoints ? config.perTaskCapPoints : points;
  }

  /// Aprueba una tarea (solo padre/tutor) y acredita puntos en el ledger.
  EngineResult<EarnOutcome> approveTask({
    required UserRole actorRole,
    required TaskInstance instance,
    required TaskTemplate template,
    required QualityRating quality,
    required int streakDays,
    required DateTime now,
    required String entryId,
  }) {
    if (actorRole != UserRole.parent && actorRole != UserRole.tutor) {
      return const EngineResult.err(
          RejectReason.notAuthorized, 'Solo padre/tutor puede aprobar');
    }
    final rollback = _checkClock(now);
    if (rollback != null) return EngineResult.err(rollback);

    if (isInstanceApproved(instance.id)) {
      return const EngineResult.err(
          RejectReason.alreadyApproved, 'Instancia ya aprobada');
    }

    String? evidenceHash;
    if (template.requiresEvidence) {
      final ev = instance.evidence;
      if (ev == null || ev.hash == null || ev.type != template.evidenceType) {
        return const EngineResult.err(
            RejectReason.missingEvidence, 'Falta evidencia válida');
      }
      if (isEvidenceUsed(ev.hash!)) {
        return const EngineResult.err(
            RejectReason.duplicateEvidence, 'Evidencia ya usada');
      }
      evidenceHash = ev.hash;
    }

    final requested = computeEarnedPoints(
      template: template,
      quality: quality,
      streakDays: streakDays,
    );

    // Tope de billetera: el exceso se pierde al ganar, no se confisca después.
    final room = config.walletCapPoints - balance;
    final granted = requested > room ? (room > 0 ? room : 0) : requested;

    final entry = LedgerEntry(
      id: entryId,
      type: LedgerEntryType.earn,
      points: granted,
      at: now,
      sourceId: instance.id,
      templateId: template.id,
      evidenceHash: evidenceHash,
      note: granted < requested ? 'Recortado por tope de billetera' : null,
    );
    _ledger.add(entry);

    return EngineResult.ok(EarnOutcome(
      entry: entry,
      requestedPoints: requested,
      grantedPoints: granted,
    ));
  }

  /// Canjea minutos de tiempo de juego (acción del niño).
  EngineResult<LedgerEntry> spendGameTime({
    required int minutes,
    required DateTime now,
    required bool conductHoldActive,
    required String entryId,
  }) {
    if (minutes <= 0) {
      return const EngineResult.err(
          RejectReason.invalidAmount, 'Minutos debe ser > 0');
    }
    final rollback = _checkClock(now);
    if (rollback != null) return EngineResult.err(rollback);

    if (conductHoldActive) {
      return const EngineResult.err(
          RejectReason.conductHold, 'Gasto pausado por conducta');
    }
    if (!_withinAllowedWindow(now)) {
      return const EngineResult.err(
          RejectReason.outsideTimeWindow, 'Fuera de la ventana horaria');
    }
    if (dailySpentMinutes(now) + minutes > config.dailySpendCapMinutes) {
      return const EngineResult.err(RejectReason.dailySpendCapExceeded,
          'Excede el tope de juego diario');
    }
    final cost = minutes * config.pointsPerGameMinute;
    if (cost > balance) {
      return const EngineResult.err(
          RejectReason.insufficientBalance, 'Saldo insuficiente');
    }

    final entry = LedgerEntry(
      id: entryId,
      type: LedgerEntryType.spend,
      points: -cost,
      at: now,
      sourceId: entryId,
      gameMinutes: minutes,
    );
    _ledger.add(entry);
    return EngineResult.ok(entry);
  }

  RejectReason? _checkClock(DateTime now) {
    final last = lastEventAt;
    if (last != null && now.isBefore(last)) return RejectReason.clockRollback;
    return null;
  }

  bool _withinAllowedWindow(DateTime now) =>
      config.allowedWindows.any((w) => w.contains(now));

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}
