/// Mapeo entre el dominio puro y mapas serializables para Firestore.
///
/// Se mantiene libre de dependencias de Firebase para poder testearlo sin el
/// SDK. El repositorio concreto (Fase 4) adapta `Timestamp` <-> ISO8601 y añade
/// los campos de scoping (familyId, childUid) que el backend gestiona.
library;

import '../economy/models.dart';

DateTime _parseDate(Object? v) => DateTime.parse(v! as String);
String _fmtDate(DateTime d) => d.toIso8601String();

// ---- Evidence --------------------------------------------------------------

Map<String, dynamic> evidenceToMap(Evidence e) => {
      'type': e.type.name,
      'hash': e.hash,
      'capturedAt': _fmtDate(e.capturedAt),
    };

Evidence evidenceFromMap(Map<String, dynamic> m) => Evidence(
      type: EvidenceType.values.byName(m['type'] as String),
      hash: m['hash'] as String?,
      capturedAt: _parseDate(m['capturedAt']),
    );

// ---- TaskTemplate ----------------------------------------------------------

Map<String, dynamic> taskTemplateToMap(TaskTemplate t) => {
      'title': t.title,
      'estimatedMinutes': t.estimatedMinutes,
      'tier': t.tier.name,
      'requiresEvidence': t.requiresEvidence,
      'evidenceType': t.evidenceType.name,
    };

TaskTemplate taskTemplateFromMap(String id, Map<String, dynamic> m) =>
    TaskTemplate(
      id: id,
      title: m['title'] as String,
      estimatedMinutes: m['estimatedMinutes'] as int,
      tier: ComplexityTier.values.byName(m['tier'] as String),
      requiresEvidence: m['requiresEvidence'] as bool? ?? false,
      evidenceType:
          EvidenceType.values.byName(m['evidenceType'] as String? ?? 'none'),
    );

// ---- TaskInstance ----------------------------------------------------------

Map<String, dynamic> taskInstanceToMap(TaskInstance i) => {
      'templateId': i.templateId,
      'status': i.status.name,
      'evidence': i.evidence == null ? null : evidenceToMap(i.evidence!),
    };

TaskInstance taskInstanceFromMap(String id, Map<String, dynamic> m) =>
    TaskInstance(
      id: id,
      templateId: m['templateId'] as String,
      status: TaskStatus.values.byName(m['status'] as String),
      evidence: m['evidence'] == null
          ? null
          : evidenceFromMap((m['evidence'] as Map).cast<String, dynamic>()),
    );

// ---- LedgerEntry -----------------------------------------------------------

Map<String, dynamic> ledgerEntryToMap(LedgerEntry e) => {
      'type': e.type.name,
      'points': e.points,
      'at': _fmtDate(e.at),
      'sourceId': e.sourceId,
      'templateId': e.templateId,
      'gameMinutes': e.gameMinutes,
      'evidenceHash': e.evidenceHash,
      'note': e.note,
    };

LedgerEntry ledgerEntryFromMap(String id, Map<String, dynamic> m) => LedgerEntry(
      id: id,
      type: LedgerEntryType.values.byName(m['type'] as String),
      points: m['points'] as int,
      at: _parseDate(m['at']),
      sourceId: m['sourceId'] as String,
      templateId: m['templateId'] as String?,
      gameMinutes: m['gameMinutes'] as int?,
      evidenceHash: m['evidenceHash'] as String?,
      note: m['note'] as String?,
    );
