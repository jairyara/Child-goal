/// Servicio de economía para la UI: consume el Worker. El cliente nunca calcula
/// ni escribe puntos; solo lee y dispara acciones.
library;

import '../api/api.dart';
import '../economy/economy.dart';
import 'evidence_service.dart';

/// Vista de un movimiento del historial (ganancia o canje).
class LedgerView {
  LedgerView({
    required this.type,
    required this.points,
    required this.at,
    this.gameMinutes,
    this.title,
    this.quality,
    this.feedback,
  });

  final String type; // 'earn' | 'spend'
  final int points;
  final DateTime at;
  final int? gameMinutes;
  final String? title;
  final String? quality;
  final String? feedback;

  bool get isEarn => type == 'earn';

  factory LedgerView.fromJson(Map<String, dynamic> m) => LedgerView(
        type: m['type'] as String,
        points: (m['points'] as num).toInt(),
        at: DateTime.fromMillisecondsSinceEpoch((m['at'] as num).toInt()),
        gameMinutes: (m['game_minutes'] as num?)?.toInt(),
        title: m['title'] as String?,
        quality: m['quality'] as String?,
        feedback: m['feedback'] as String?,
      );
}

/// Puntos que otorgaría una tarea con cierta calidad (vista previa). Usa el
/// mismo motor que el servidor (sin racha/repetición, solo estimación base).
int previewPoints({
  required int estimatedMinutes,
  required String tier,
  required QualityRating quality,
}) {
  final template = TaskTemplate(
    id: '',
    title: '',
    estimatedMinutes: estimatedMinutes,
    tier: ComplexityTier.values.byName(tier),
    requiresEvidence: false,
    evidenceType: EvidenceType.none,
  );
  return EconomyEngine().computeEarnedPoints(
    template: template,
    quality: quality,
    streakDays: 0,
  );
}

/// Vista de una plantilla de tarea.
class TemplateView {
  TemplateView({
    required this.id,
    required this.title,
    required this.estimatedMinutes,
    required this.tier,
    required this.requiresEvidence,
    required this.evidenceType,
    this.maxPerDay = 0,
    this.allowedWeekdays = '',
  });

  final String id;
  final String title;
  final int estimatedMinutes;
  final String tier;
  final bool requiresEvidence;
  final String evidenceType;
  final int maxPerDay; // 0 = sin límite
  final String allowedWeekdays; // CSV 1-7 (lun-dom); '' = todos

  factory TemplateView.fromJson(Map<String, dynamic> m) => TemplateView(
        id: m['id'] as String,
        title: m['title'] as String? ?? '(sin título)',
        estimatedMinutes: (m['estimated_minutes'] as num?)?.toInt() ?? 0,
        tier: m['tier'] as String? ?? 'routine',
        requiresEvidence: (m['requires_evidence'] as num?)?.toInt() == 1,
        evidenceType: m['evidence_type'] as String? ?? 'none',
        maxPerDay: (m['max_per_day'] as num?)?.toInt() ?? 0,
        allowedWeekdays: m['allowed_weekdays'] as String? ?? '',
      );
}

/// Vista de una tarea pendiente de aprobación.
class PendingTaskView {
  PendingTaskView({
    required this.instanceId,
    required this.title,
    required this.estimatedMinutes,
    required this.tier,
    required this.childUid,
    required this.evidenceHash,
  });

  final String instanceId;
  final String title;
  final int estimatedMinutes;
  final String tier;
  final String childUid;
  final String? evidenceHash;

  factory PendingTaskView.fromJson(Map<String, dynamic> m) => PendingTaskView(
        instanceId: m['id'] as String,
        title: m['title'] as String? ?? '(tarea)',
        estimatedMinutes: (m['estimated_minutes'] as num?)?.toInt() ?? 0,
        tier: m['tier'] as String? ?? 'routine',
        childUid: m['child_uid'] as String? ?? '',
        evidenceHash: m['evidence_hash'] as String?,
      );

  /// URL para mostrar la foto (requiere header de auth).
  String? get evidenceUrl =>
      evidenceHash == null ? null : '${Api.baseUrl}/evidence/$evidenceHash';
}

/// Vista de un miembro niño (para conduct hold).
class MemberView {
  MemberView({required this.uid, required this.name, required this.holdActive});

  final String uid;
  final String name;
  final bool holdActive;

  factory MemberView.fromJson(Map<String, dynamic> m) {
    final until = (m['conduct_hold_until'] as num?)?.toInt();
    return MemberView(
      uid: m['uid'] as String,
      name: m['display_name'] as String? ?? m['uid'] as String,
      holdActive: until != null && until > DateTime.now().millisecondsSinceEpoch,
    );
  }
}

/// Novedad para el niño: una tarea o canje que el padre resolvió.
class NotificationView {
  NotificationView({
    required this.kind,
    required this.status,
    required this.at,
    this.title,
    this.points,
    this.feedback,
    this.minutes,
  });

  final String kind; // 'task' | 'redemption'
  final String status; // 'approved' | 'rejected'
  final DateTime at;
  final String? title;
  final int? points;
  final String? feedback;
  final int? minutes;

  bool get approved => status == 'approved';
  bool get isTask => kind == 'task';

  factory NotificationView.fromJson(Map<String, dynamic> m) => NotificationView(
        kind: m['kind'] as String? ?? 'task',
        status: m['status'] as String? ?? 'approved',
        at: DateTime.fromMillisecondsSinceEpoch((m['at'] as num?)?.toInt() ?? 0),
        title: m['title'] as String?,
        points: (m['points'] as num?)?.toInt(),
        feedback: m['feedback'] as String?,
        minutes: (m['minutes'] as num?)?.toInt(),
      );
}

/// Solicitud de canje pendiente (cuando la familia exige aprobación).
class RedemptionView {
  RedemptionView({
    required this.id,
    required this.childName,
    required this.minutes,
    required this.createdAt,
  });

  final String id;
  final String childName;
  final int minutes;
  final DateTime createdAt;

  factory RedemptionView.fromJson(Map<String, dynamic> m) => RedemptionView(
        id: m['id'] as String,
        childName: m['display_name'] as String? ?? m['child_uid'] as String? ?? 'Niño',
        minutes: (m['minutes'] as num?)?.toInt() ?? 0,
        createdAt:
            DateTime.fromMillisecondsSinceEpoch((m['created_at'] as num?)?.toInt() ?? 0),
      );
}

class EconomyService {
  final Api _api = Api.instance;

  Future<List<TemplateView>> templates() async {
    final data = await _api.getJson('/templates') as List;
    return data.map((e) => TemplateView.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<int> walletBalance([String? childUid]) async {
    final path = childUid == null ? '/wallet' : '/wallet?childUid=$childUid';
    final data = await _api.getJson(path) as Map<String, dynamic>;
    return (data['balance'] as num?)?.toInt() ?? 0;
  }

  Future<List<PendingTaskView>> pendingApprovals() async {
    final data = await _api.getJson('/pending') as List;
    return data.map((e) => PendingTaskView.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<MemberView>> children() async {
    final data = await _api.getJson('/children') as List;
    return data.map((e) => MemberView.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> markTaskDone({
    required TemplateView template,
    CapturedEvidence? evidence,
  }) =>
      _api.postJson('/tasks/done', {
        'templateId': template.id,
        if (evidence != null)
          'evidence': {
            'type': evidence.type.name,
            'hash': evidence.hash,
            'capturedAt': evidence.capturedAt.millisecondsSinceEpoch,
          },
      });

  /// Canjea tiempo. Si la familia exige aprobación, devuelve pending=true.
  Future<({bool pending, int balance})> spendGameTime({required int minutes}) async {
    final data = await _api.postJson('/spendGameTime', {'minutes': minutes})
        as Map<String, dynamic>;
    if (data['pending'] == true) return (pending: true, balance: 0);
    return (pending: false, balance: (data['balance'] as num).toInt());
  }

  Future<List<NotificationView>> notifications([String? childUid]) async {
    final path = childUid == null ? '/notifications' : '/notifications?childUid=$childUid';
    final data = await _api.getJson(path) as List;
    return data
        .map((e) => NotificationView.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Marca las novedades actuales como vistas (las quita de la lista).
  Future<void> markNotificationsSeen() =>
      _api.postJson('/notifications/seen', {});

  Future<List<RedemptionView>> pendingRedemptions() async {
    final data = await _api.getJson('/redemptions/pending') as List;
    return data
        .map((e) => RedemptionView.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> approveRedemption(String id) =>
      _api.postJson('/redemptions/$id/approve', {});

  Future<void> rejectRedemption(String id) =>
      _api.postJson('/redemptions/$id/reject', {});

  Future<bool> redemptionsNeedApproval() async {
    final data = await _api.getJson('/family/settings') as Map<String, dynamic>;
    return data['redemptionsNeedApproval'] == true;
  }

  Future<void> setRedemptionsNeedApproval(bool value) =>
      _api.postJson('/family/settings', {'redemptionsNeedApproval': value});

  /// Aprueba y devuelve (puntos otorgados, saldo nuevo).
  Future<(int granted, int balance)> approveTask({
    required String instanceId,
    required QualityRating quality,
    String? feedback,
  }) async {
    final data = await _api.postJson('/approveTask', {
      'instanceId': instanceId,
      'quality': quality.name,
      if (feedback != null && feedback.trim().isNotEmpty) 'feedback': feedback.trim(),
    }) as Map<String, dynamic>;
    return ((data['granted'] as num).toInt(), (data['balance'] as num).toInt());
  }

  Future<List<LedgerView>> ledger([String? childUid]) async {
    final path = childUid == null ? '/ledger' : '/ledger?childUid=$childUid';
    final data = await _api.getJson(path) as List;
    return data.map((e) => LedgerView.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> rejectTask(String instanceId) =>
      _api.postJson('/tasks/$instanceId/reject', {});

  Future<void> createTemplate({
    required String title,
    required int estimatedMinutes,
    required ComplexityTier tier,
    bool requiresEvidence = false,
    EvidenceType evidenceType = EvidenceType.none,
    int maxPerDay = 0,
    String allowedWeekdays = '',
  }) =>
      _api.postJson('/templates', {
        'title': title,
        'estimatedMinutes': estimatedMinutes,
        'tier': tier.name,
        'requiresEvidence': requiresEvidence,
        'evidenceType': evidenceType.name,
        'maxPerDay': maxPerDay,
        'allowedWeekdays': allowedWeekdays,
      });

  Future<void> updateTemplate({
    required String id,
    required String title,
    required int estimatedMinutes,
    required ComplexityTier tier,
    bool requiresEvidence = false,
    EvidenceType evidenceType = EvidenceType.none,
    int maxPerDay = 0,
    String allowedWeekdays = '',
  }) =>
      _api.putJson('/templates/$id', {
        'title': title,
        'estimatedMinutes': estimatedMinutes,
        'tier': tier.name,
        'requiresEvidence': requiresEvidence,
        'evidenceType': evidenceType.name,
        'maxPerDay': maxPerDay,
        'allowedWeekdays': allowedWeekdays,
      });

  Future<void> setConductHold({
    required String childUid,
    required bool active,
  }) =>
      _api.postJson('/conductHold', {'childUid': childUid, 'active': active});
}
