/// Modelos de dominio del motor económico (Dart puro, sin Flutter).
///
/// Toda la economía se deriva de un ledger append-only: el saldo, la
/// idempotencia y el anti-reúso de evidencia son funciones del ledger, nunca
/// campos mutables editables por el cliente.
library;

/// Roles de usuario. El rol vive como custom claim en el servidor; el niño
/// nunca puede auto-promoverse a [parent].
enum UserRole { parent, tutor, child }

/// Nivel de complejidad de una tarea, categorizado por carga cognitiva /
/// fricción. El multiplicador [m] está acotado a [1.0, 2.0]: a M=1 el ratio es
/// 2:1 (el piso) y a M=2 es 1:1 (el techo de generosidad). Nunca M>2 o la
/// economía se vuelve farmeable.
enum ComplexityTier {
  /// Rutinaria / baja fricción: hacer la cama, sacar la basura.
  routine(1.0),

  /// Mantenimiento doméstico: lavar platos, doblar ropa.
  maintenance(1.25),

  /// Esfuerzo físico + responsabilidad: limpieza profunda, cuidar mascota.
  effortResponsibility(1.5),

  /// Carga cognitiva media: deberes escolares, práctica.
  cognitiveMedium(1.75),

  /// Alta carga cognitiva: lectura + debate, estudio para examen.
  cognitiveHigh(2.0);

  const ComplexityTier(this.m);

  /// Multiplicador de complejidad (M).
  final double m;
}

/// Calificación de calidad que aplica el padre al aprobar.
///
/// Es una FRACCIÓN de lo que la tarea vale (Excelente = 100%), no un bono que
/// sume por encima. Así la calidad nunca empuja el ratio por encima del techo
/// que define la dificultad (M); el mejor caso posible es 1:1 (M=2 + Excelente).
/// Ok y Mal son recortes desde arriba: la mediocridad paga visiblemente menos.
enum QualityRating {
  poor(0.3),
  ok(0.75),
  excellent(1.0);

  const QualityRating(this.factor);

  final double factor;
}

/// Tipo de evidencia esperada para validar una tarea.
enum EvidenceType {
  /// Foto in-app antes/después (tareas físicas).
  photoBeforeAfter,

  /// Cronómetro de sesión + resumen (lectura).
  readingTimerSummary,

  /// El debate con el padre es la verificación (comprensión).
  debate,

  /// Foto del cuaderno/pantalla (deberes).
  homeworkPhoto,

  /// Sin evidencia adjunta.
  none,
}

/// Evidencia adjunta a una instancia de tarea. El [hash] permite detectar
/// reúso de la misma foto; [capturedAt] usa hora de servidor.
class Evidence {
  const Evidence({
    required this.type,
    this.hash,
    required this.capturedAt,
  });

  final EvidenceType type;
  final String? hash;
  final DateTime capturedAt;
}

/// Plantilla de tarea creada por el padre. El niño NUNCA edita [estimatedMinutes]
/// ni [tier]: eso cerraría el vector de inflar el tiempo estimado.
class TaskTemplate {
  const TaskTemplate({
    required this.id,
    required this.title,
    required this.estimatedMinutes,
    required this.tier,
    this.requiresEvidence = false,
    this.evidenceType = EvidenceType.none,
  });

  final String id;
  final String title;
  final int estimatedMinutes;
  final ComplexityTier tier;
  final bool requiresEvidence;
  final EvidenceType evidenceType;
}

/// Estado de una instancia concreta de tarea.
enum TaskStatus { pending, pendingApproval, approved, rejected }

/// Una instancia concreta de una tarea que el niño marca como hecha.
class TaskInstance {
  const TaskInstance({
    required this.id,
    required this.templateId,
    this.evidence,
    this.status = TaskStatus.pending,
  });

  final String id;
  final String templateId;
  final Evidence? evidence;
  final TaskStatus status;
}

/// Tipo de movimiento en el ledger.
enum LedgerEntryType { earn, spend }

/// Asiento inmutable del ledger. [points] es con signo: ganancia positiva,
/// gasto negativo. Todo el estado de la economía se deriva de la lista de
/// asientos; este objeto nunca se edita una vez creado.
class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.type,
    required this.points,
    required this.at,
    required this.sourceId,
    this.templateId,
    this.gameMinutes,
    this.evidenceHash,
    this.note,
  });

  final String id;
  final LedgerEntryType type;

  /// Puntos con signo (earn > 0, spend < 0).
  final int points;

  /// Hora de servidor del asiento (fuente para detección de rollback de reloj).
  final DateTime at;

  /// Id de la instancia de tarea (earn) o id del gasto (spend).
  final String sourceId;

  /// Plantilla de origen, en asientos de ganancia (para rendimientos
  /// decrecientes por repetición).
  final String? templateId;

  /// Minutos de juego canjeados, en asientos de gasto.
  final int? gameMinutes;

  /// Hash de la evidencia consumida (para dedup anti-reúso).
  final String? evidenceHash;

  final String? note;
}
