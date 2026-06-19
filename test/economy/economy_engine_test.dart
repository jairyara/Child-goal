import 'package:child_goal/economy/economy.dart';
import 'package:flutter_test/flutter_test.dart';

// Fechas ancla (hora de servidor simulada).
//   2026-06-15 = lunes  -> dentro de ventana L–V 17:00–19:30
final monday1600 = DateTime(2026, 6, 15, 16, 0); // fuera de ventana (earn ok)
final monday1700 = DateTime(2026, 6, 15, 17, 0);
final monday1730 = DateTime(2026, 6, 15, 17, 30);
final monday1800 = DateTime(2026, 6, 15, 18, 0);
final monday2100 = DateTime(2026, 6, 15, 21, 0); // fuera de ventana

const routine = TaskTemplate(
  id: 'tpl-routine',
  title: 'Tender la cama',
  estimatedMinutes: 60,
  tier: ComplexityTier.routine,
);

const cognitiveHigh = TaskTemplate(
  id: 'tpl-cog',
  title: 'Lectura + debate',
  estimatedMinutes: 60,
  tier: ComplexityTier.cognitiveHigh,
);

const photoTask = TaskTemplate(
  id: 'tpl-photo',
  title: 'Lavar la loza',
  estimatedMinutes: 30,
  tier: ComplexityTier.maintenance,
  requiresEvidence: true,
  evidenceType: EvidenceType.photoBeforeAfter,
);

TaskInstance instance(String id, String templateId, {Evidence? evidence}) =>
    TaskInstance(id: id, templateId: templateId, evidence: evidence);

LedgerEntry seedEarn(int points, DateTime at) => LedgerEntry(
      id: 'seed-$at',
      type: LedgerEntryType.earn,
      points: points,
      at: at,
      sourceId: 'seed',
    );

void main() {
  group('computeEarnedPoints — ratio y multiplicadores', () {
    final engine = EconomyEngine();

    test('M=1 Excelente respeta el ancla 2:1', () {
      // 60 min esfuerzo, excelente (×1.0) -> 300 pts -> 30 min juego. 2:1.
      final pts = engine.computeEarnedPoints(
        template: routine,
        quality: QualityRating.excellent,
        streakDays: 0,
      );
      expect(pts, 300);
    });

    test('M=1 Ok es un recorte (no llega al ancla)', () {
      final pts = engine.computeEarnedPoints(
        template: routine,
        quality: QualityRating.ok,
        streakDays: 0,
      );
      expect(pts, 225); // 60*5*1*0.75
    });

    test('M=2 Excelente da tasa 1:1 (techo) y queda en el tope por tarea', () {
      final pts = engine.computeEarnedPoints(
        template: cognitiveHigh,
        quality: QualityRating.excellent,
        streakDays: 0,
      );
      expect(pts, 600); // 60*5*2*1.0 = 600 -> 60 min juego, 1:1.
    });

    test('el tope por tarea recorta una mega-tarea', () {
      const bigTask = TaskTemplate(
        id: 'big',
        title: 'Proyecto largo',
        estimatedMinutes: 120,
        tier: ComplexityTier.cognitiveHigh,
      );
      final pts = engine.computeEarnedPoints(
        template: bigTask,
        quality: QualityRating.ok,
        streakDays: 0,
      ); // raw 1200, recortado a 600.
      expect(pts, 600);
    });

    test('calidad pobre recorta a 0.3 (la mediocridad paga poco)', () {
      final pts = engine.computeEarnedPoints(
        template: routine,
        quality: QualityRating.poor,
        streakDays: 0,
      );
      expect(pts, 90); // 60*5*1*0.3
    });

    test('bonus de racha +5%/día con tope +25%', () {
      final s5 = engine.computeEarnedPoints(
        template: routine,
        quality: QualityRating.excellent,
        streakDays: 5,
      );
      expect(s5, 375); // 300 * 1.25
      final s10 = engine.computeEarnedPoints(
        template: routine,
        quality: QualityRating.excellent,
        streakDays: 10,
      );
      expect(s10, 375); // racha clamp a 5 días
    });
  });

  group('approveTask — autorización e idempotencia', () {
    test('el niño NO puede aprobar', () {
      final engine = EconomyEngine();
      final r = engine.approveTask(
        actorRole: UserRole.child,
        instance: instance('i1', routine.id),
        template: routine,
        quality: QualityRating.ok,
        streakDays: 0,
        now: monday1700,
        entryId: 'e1',
      );
      expect(r.ok, false);
      expect(r.reason, RejectReason.notAuthorized);
    });

    test('el padre aprueba y acredita el saldo', () {
      final engine = EconomyEngine();
      final r = engine.approveTask(
        actorRole: UserRole.parent,
        instance: instance('i1', routine.id),
        template: routine,
        quality: QualityRating.excellent,
        streakDays: 0,
        now: monday1700,
        entryId: 'e1',
      );
      expect(r.ok, true);
      expect(r.value!.grantedPoints, 300);
      expect(engine.balance, 300);
    });

    test('idempotencia: aprobar dos veces la misma instancia se rechaza', () {
      final engine = EconomyEngine();
      final inst = instance('i1', routine.id);
      engine.approveTask(
        actorRole: UserRole.parent,
        instance: inst,
        template: routine,
        quality: QualityRating.excellent,
        streakDays: 0,
        now: monday1700,
        entryId: 'e1',
      );
      final second = engine.approveTask(
        actorRole: UserRole.parent,
        instance: inst,
        template: routine,
        quality: QualityRating.excellent,
        streakDays: 0,
        now: monday1730,
        entryId: 'e2',
      );
      expect(second.reason, RejectReason.alreadyApproved);
      expect(engine.balance, 300); // sin doble crédito
    });
  });

  group('approveTask — evidencia', () {
    test('rechaza si falta evidencia requerida', () {
      final engine = EconomyEngine();
      final r = engine.approveTask(
        actorRole: UserRole.parent,
        instance: instance('i1', photoTask.id),
        template: photoTask,
        quality: QualityRating.ok,
        streakDays: 0,
        now: monday1700,
        entryId: 'e1',
      );
      expect(r.reason, RejectReason.missingEvidence);
    });

    test('rechaza reúso del mismo hash de foto', () {
      final engine = EconomyEngine();
      final ev = Evidence(
        type: EvidenceType.photoBeforeAfter,
        hash: 'abc123',
        capturedAt: monday1700,
      );
      final first = engine.approveTask(
        actorRole: UserRole.parent,
        instance: instance('i1', photoTask.id, evidence: ev),
        template: photoTask,
        quality: QualityRating.ok,
        streakDays: 0,
        now: monday1700,
        entryId: 'e1',
      );
      expect(first.ok, true);

      final reused = engine.approveTask(
        actorRole: UserRole.parent,
        instance: instance('i2', photoTask.id, evidence: ev),
        template: photoTask,
        quality: QualityRating.ok,
        streakDays: 0,
        now: monday1730,
        entryId: 'e2',
      );
      expect(reused.reason, RejectReason.duplicateEvidence);
    });
  });

  group('approveTask — topes y anti-grinding', () {
    test('tope de billetera recorta el exceso al ganar', () {
      final engine = EconomyEngine(
        config: const EconomyConfig(walletCapPoints: 500),
      );
      final r = engine.approveTask(
        actorRole: UserRole.parent,
        instance: instance('i1', cognitiveHigh.id),
        template: cognitiveHigh, // pide 600
        quality: QualityRating.excellent,
        streakDays: 0,
        now: monday1700,
        entryId: 'e1',
      );
      expect(r.value!.requestedPoints, 600);
      expect(r.value!.grantedPoints, 500); // recortado a la billetera
      expect(r.value!.walletCapped, true);
      expect(engine.balance, 500);
    });

  });

  group('seguridad temporal', () {
    test('rechaza rollback de reloj al aprobar', () {
      final engine = EconomyEngine();
      engine.approveTask(
        actorRole: UserRole.parent,
        instance: instance('i1', routine.id),
        template: routine,
        quality: QualityRating.ok,
        streakDays: 0,
        now: monday1800,
        entryId: 'e1',
      );
      final back = engine.approveTask(
        actorRole: UserRole.parent,
        instance: instance('i2', routine.id),
        template: routine,
        quality: QualityRating.ok,
        streakDays: 0,
        now: monday1700, // antes del último evento
        entryId: 'e2',
      );
      expect(back.reason, RejectReason.clockRollback);
    });
  });

  group('spendGameTime — ventanas, topes y saldo', () {
    EconomyEngine richEngine() =>
        EconomyEngine(initialLedger: [seedEarn(1080, monday1600)]);

    test('gasta dentro de la ventana y descuenta saldo y minutos', () {
      final engine = richEngine();
      final r = engine.spendGameTime(
        minutes: 30,
        now: monday1800,
        conductHoldActive: false,
        entryId: 's1',
      );
      expect(r.ok, true);
      expect(engine.balance, 1080 - 300);
      expect(engine.dailySpentMinutes(monday1800), 30);
    });

    test('rechaza gasto fuera de la ventana horaria', () {
      final engine = richEngine();
      final r = engine.spendGameTime(
        minutes: 30,
        now: monday2100,
        conductHoldActive: false,
        entryId: 's1',
      );
      expect(r.reason, RejectReason.outsideTimeWindow);
    });

    test('rechaza al exceder el tope de juego diario (90 min)', () {
      final engine = richEngine();
      final first = engine.spendGameTime(
        minutes: 60,
        now: monday1700,
        conductHoldActive: false,
        entryId: 's1',
      );
      expect(first.ok, true);
      final second = engine.spendGameTime(
        minutes: 40, // 60 + 40 = 100 > 90
        now: monday1730,
        conductHoldActive: false,
        entryId: 's2',
      );
      expect(second.reason, RejectReason.dailySpendCapExceeded);
    });

    test('rechaza con saldo insuficiente', () {
      final engine = EconomyEngine(); // saldo 0
      final r = engine.spendGameTime(
        minutes: 10,
        now: monday1800,
        conductHoldActive: false,
        entryId: 's1',
      );
      expect(r.reason, RejectReason.insufficientBalance);
    });

    test('rechaza si hay conduct hold activo', () {
      final engine = richEngine();
      final r = engine.spendGameTime(
        minutes: 10,
        now: monday1800,
        conductHoldActive: true,
        entryId: 's1',
      );
      expect(r.reason, RejectReason.conductHold);
    });

    test('rechaza minutos no positivos', () {
      final engine = richEngine();
      final r = engine.spendGameTime(
        minutes: 0,
        now: monday1800,
        conductHoldActive: false,
        entryId: 's1',
      );
      expect(r.reason, RejectReason.invalidAmount);
    });
  });

  group('computeStreakDays', () {
    final sun = DateTime(2026, 6, 14, 18, 0); // domingo (ayer de monday)
    final sat = DateTime(2026, 6, 13, 18, 0); // sábado
    final fri = DateTime(2026, 6, 12, 18, 0); // viernes

    test('sin ganancias previas la racha es 0', () {
      final engine = EconomyEngine();
      expect(engine.computeStreakDays(monday1800), 0);
    });

    test('días consecutivos previos suman racha', () {
      final engine = EconomyEngine(initialLedger: [
        seedEarn(300, sun),
        seedEarn(300, sat),
      ]);
      expect(engine.computeStreakDays(monday1800), 2);
    });

    test('un hueco corta la racha', () {
      // Hay ganancia el viernes pero NO el sábado/domingo -> racha 0.
      final engine = EconomyEngine(initialLedger: [seedEarn(300, fri)]);
      expect(engine.computeStreakDays(monday1800), 0);
    });
  });

  group('ledger como fuente de verdad', () {
    test('el saldo se deriva de los asientos', () {
      final engine = EconomyEngine(initialLedger: [
        seedEarn(300, monday1600),
        seedEarn(150, monday1700),
      ]);
      expect(engine.balance, 450);
    });

    test('ganar y luego gastar deja el saldo correcto', () {
      final engine = EconomyEngine();
      engine.approveTask(
        actorRole: UserRole.parent,
        instance: instance('i1', cognitiveHigh.id),
        template: cognitiveHigh,
        quality: QualityRating.excellent,
        streakDays: 0,
        now: monday1700,
        entryId: 'e1',
      );
      engine.spendGameTime(
        minutes: 30,
        now: monday1800,
        conductHoldActive: false,
        entryId: 's1',
      );
      expect(engine.balance, 600 - 300);
    });
  });
}
