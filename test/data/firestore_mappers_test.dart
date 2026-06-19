import 'package:child_goal/data/firestore_mappers.dart';
import 'package:child_goal/economy/economy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('round-trip de serialización', () {
    test('LedgerEntry (earn) sobrevive ida y vuelta', () {
      final e = LedgerEntry(
        id: 'e1',
        type: LedgerEntryType.earn,
        points: 300,
        at: DateTime(2026, 6, 15, 17, 0),
        sourceId: 'i1',
        templateId: 'tpl-routine',
        evidenceHash: 'abc123',
        note: null,
      );
      final back = ledgerEntryFromMap('e1', ledgerEntryToMap(e));
      expect(back.type, e.type);
      expect(back.points, e.points);
      expect(back.at, e.at);
      expect(back.sourceId, e.sourceId);
      expect(back.templateId, e.templateId);
      expect(back.evidenceHash, e.evidenceHash);
    });

    test('LedgerEntry (spend) conserva minutos', () {
      final e = LedgerEntry(
        id: 's1',
        type: LedgerEntryType.spend,
        points: -300,
        at: DateTime(2026, 6, 15, 18, 0),
        sourceId: 's1',
        gameMinutes: 30,
      );
      final back = ledgerEntryFromMap('s1', ledgerEntryToMap(e));
      expect(back.points, -300);
      expect(back.gameMinutes, 30);
    });

    test('TaskTemplate sobrevive ida y vuelta', () {
      const t = TaskTemplate(
        id: 'tpl-photo',
        title: 'Lavar la loza',
        estimatedMinutes: 30,
        tier: ComplexityTier.maintenance,
        requiresEvidence: true,
        evidenceType: EvidenceType.photoBeforeAfter,
      );
      final back = taskTemplateFromMap('tpl-photo', taskTemplateToMap(t));
      expect(back.title, t.title);
      expect(back.estimatedMinutes, t.estimatedMinutes);
      expect(back.tier, t.tier);
      expect(back.requiresEvidence, true);
      expect(back.evidenceType, EvidenceType.photoBeforeAfter);
    });

    test('TaskInstance con evidencia sobrevive ida y vuelta', () {
      final i = TaskInstance(
        id: 'i1',
        templateId: 'tpl-photo',
        status: TaskStatus.pendingApproval,
        evidence: Evidence(
          type: EvidenceType.photoBeforeAfter,
          hash: 'xyz',
          capturedAt: DateTime(2026, 6, 15, 17, 30),
        ),
      );
      final back = taskInstanceFromMap('i1', taskInstanceToMap(i));
      expect(back.templateId, i.templateId);
      expect(back.status, TaskStatus.pendingApproval);
      expect(back.evidence!.type, EvidenceType.photoBeforeAfter);
      expect(back.evidence!.hash, 'xyz');
      expect(back.evidence!.capturedAt, i.evidence!.capturedAt);
    });

    test('TaskInstance sin evidencia mapea null', () {
      const i = TaskInstance(
        id: 'i2',
        templateId: 'tpl-routine',
        status: TaskStatus.pending,
      );
      final back = taskInstanceFromMap('i2', taskInstanceToMap(i));
      expect(back.evidence, isNull);
      expect(back.status, TaskStatus.pending);
    });
  });
}
