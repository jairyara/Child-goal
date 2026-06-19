import 'package:flutter/material.dart';

import '../api/api.dart';
import '../app/session.dart';
import '../economy/economy.dart';
import '../services/economy_service.dart';
import 'ledger_tile.dart';
import 'rules_screen.dart';
import 'ui_util.dart';

/// Vista del padre/tutor: aprobaciones, tareas, historial y conducta.
class ParentHome extends StatefulWidget {
  const ParentHome({super.key, required this.session});

  final Session session;

  @override
  State<ParentHome> createState() => _ParentHomeState();
}

class _ParentHomeState extends State<ParentHome>
    with SingleTickerProviderStateMixin, SafeState<ParentHome> {
  final EconomyService _econ = EconomyService();
  late final TabController _tab;

  late Future<List<PendingTaskView>> _pendingF;
  late Future<List<TemplateView>> _templatesF;
  late Future<List<MemberView>> _childrenF;
  late Future<List<RedemptionView>> _redemptionsF;
  Future<List<LedgerView>>? _ledgerF;
  Future<bool>? _needApprovalF;
  LedgerFilter _histFilter = LedgerFilter.all;

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 4, vsync: this);
    _tab.addListener(() {
      if (!_tab.indexIsChanging) _refreshCurrent();
    });
    _pendingF = _econ.pendingApprovals();
    _redemptionsF = _econ.pendingRedemptions();
    _templatesF = _econ.templates();
    _childrenF = _econ.children();
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  void _refreshCurrent() {
    switch (_tab.index) {
      case 0:
        safeSet(() {
          _pendingF = _econ.pendingApprovals();
          _redemptionsF = _econ.pendingRedemptions();
        });
      case 1:
        safeSet(() => _templatesF = _econ.templates());
      case 2:
        safeSet(() => _ledgerF = _loadLedger());
      case 3:
        safeSet(() {
          _childrenF = _econ.children();
          _needApprovalF = _econ.redemptionsNeedApproval();
        });
    }
  }

  Future<void> _approveRedemption(RedemptionView r) async {
    try {
      await _econ.approveRedemption(r.id);
      if (mounted) showSnack(context, 'Canje aprobado: ${r.minutes} min 🎮');
      safeSet(() => _redemptionsF = _econ.pendingRedemptions());
    } catch (e) {
      if (mounted) showSnack(context, describeError(e), error: true);
    }
  }

  Future<void> _rejectRedemption(RedemptionView r) async {
    try {
      await _econ.rejectRedemption(r.id);
      if (mounted) showSnack(context, 'Canje rechazado');
      safeSet(() => _redemptionsF = _econ.pendingRedemptions());
    } catch (e) {
      if (mounted) showSnack(context, describeError(e), error: true);
    }
  }

  /// Historial del primer niño de la familia.
  Future<List<LedgerView>> _loadLedger() async {
    final kids = await _econ.children();
    if (kids.isEmpty) return [];
    return _econ.ledger(kids.first.uid);
  }

  // ---- Acciones ------------------------------------------------------------

  Future<void> _openApproval(PendingTaskView t) async {
    final feedbackC = TextEditingController();
    final chosen = await showDialog<QualityRating>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t.title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${t.estimatedMinutes} min · ${tierLabel(t.tier)}'),
              if (t.evidenceUrl != null) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(
                    t.evidenceUrl!,
                    height: 180,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    headers: {'Authorization': 'Bearer ${Api.instance.token}'},
                    errorBuilder: (context, error, stack) =>
                        const Text('No se pudo cargar la foto'),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              const Text('Comentario para el niño (opcional):'),
              TextField(
                controller: feedbackC,
                maxLines: 2,
                decoration: const InputDecoration(
                  hintText: '¡Bien hecho! / Te faltó...',
                ),
              ),
              const SizedBox(height: 16),
              const Text('¿Qué tan bien lo hizo? (puntos que gana)'),
              const SizedBox(height: 8),
              _qualityRow(t, feedbackC),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
        ],
      ),
    );
    if (chosen != null) {
      try {
        final (granted, _) = await _econ.approveTask(
          instanceId: t.instanceId,
          quality: chosen,
          feedback: feedbackC.text,
        );
        if (mounted) showSnack(context, 'Aprobada: +$granted puntos 🎉');
        safeSet(() => _pendingF = _econ.pendingApprovals());
      } catch (e) {
        if (mounted) showSnack(context, describeError(e), error: true);
      }
    }
  }

  Widget _qualityRow(PendingTaskView t, TextEditingController feedbackC) {
    final options = [
      (QualityRating.poor, 'Mal'),
      (QualityRating.ok, 'Ok'),
      (QualityRating.excellent, 'Excelente'),
    ];
    return Column(
      children: options.map((o) {
        final pts = previewPoints(
          estimatedMinutes: t.estimatedMinutes,
          tier: t.tier,
          quality: o.$1,
        );
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () => Navigator.pop(context, o.$1),
              child: Text('${o.$2}   →   +$pts pts'),
            ),
          ),
        );
      }).toList(),
    );
  }

  Future<void> _reject(PendingTaskView t) async {
    try {
      await _econ.rejectTask(t.instanceId);
      if (mounted) showSnack(context, 'Rechazada');
      safeSet(() => _pendingF = _econ.pendingApprovals());
    } catch (e) {
      if (mounted) showSnack(context, describeError(e), error: true);
    }
  }

  Future<void> _editTemplate({TemplateView? existing}) async {
    final titleC = TextEditingController(text: existing?.title ?? '');
    final minC =
        TextEditingController(text: '${existing?.estimatedMinutes ?? 30}');
    var tier = ComplexityTier.values.byName(existing?.tier ?? 'routine');
    var needsPhoto = existing?.requiresEvidence ?? false;
    final maxC = TextEditingController(text: '${existing?.maxPerDay ?? 0}');
    final selectedDays = <int>{
      ...(existing?.allowedWeekdays ?? '')
          .split(',')
          .where((s) => s.isNotEmpty)
          .map(int.parse),
    };
    const dayLabels = ['L', 'M', 'X', 'J', 'V', 'S', 'D']; // 1..7

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(existing == null ? 'Nueva tarea' : 'Editar tarea'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(controller: titleC, decoration: const InputDecoration(labelText: 'Título')),
                TextField(
                  controller: minC,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Minutos estimados'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<ComplexityTier>(
                  initialValue: tier,
                  decoration: const InputDecoration(labelText: 'Complejidad'),
                  items: ComplexityTier.values
                      .map((t) => DropdownMenuItem(
                            value: t,
                            child: Text('${tierLabel(t.name)} (×${t.m})'),
                          ))
                      .toList(),
                  onChanged: (v) => setLocal(() => tier = v ?? tier),
                ),
                TextField(
                  controller: maxC,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Máx. veces por día (0 = 5 por defecto)',
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Días que aplica (ninguno = todos):'),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  children: List.generate(7, (i) {
                    final day = i + 1;
                    return FilterChip(
                      label: Text(dayLabels[i]),
                      selected: selectedDays.contains(day),
                      onSelected: (s) => setLocal(() {
                        if (s) {
                          selectedDays.add(day);
                        } else {
                          selectedDays.remove(day);
                        }
                      }),
                    );
                  }),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Requiere foto'),
                  value: needsPhoto,
                  onChanged: (v) => setLocal(() => needsPhoto = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Guardar')),
          ],
        ),
      ),
    );
    if (saved == true && titleC.text.trim().isNotEmpty) {
      try {
        final evidenceType =
            needsPhoto ? EvidenceType.photoBeforeAfter : EvidenceType.none;
        final maxPerDay = int.tryParse(maxC.text) ?? 0;
        final weekdaysCsv = (selectedDays.toList()..sort()).join(',');
        if (existing == null) {
          await _econ.createTemplate(
            title: titleC.text.trim(),
            estimatedMinutes: int.tryParse(minC.text) ?? 30,
            tier: tier,
            requiresEvidence: needsPhoto,
            evidenceType: evidenceType,
            maxPerDay: maxPerDay,
            allowedWeekdays: weekdaysCsv,
          );
        } else {
          await _econ.updateTemplate(
            id: existing.id,
            title: titleC.text.trim(),
            estimatedMinutes: int.tryParse(minC.text) ?? 30,
            tier: tier,
            requiresEvidence: needsPhoto,
            evidenceType: evidenceType,
            maxPerDay: maxPerDay,
            allowedWeekdays: weekdaysCsv,
          );
        }
        if (mounted) showSnack(context, 'Tarea guardada ✅');
        safeSet(() => _templatesF = _econ.templates());
      } catch (e) {
        if (mounted) showSnack(context, describeError(e), error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Panel (padre)'),
        actions: [
          IconButton(
            icon: const Icon(Icons.menu_book),
            tooltip: 'Cómo funciona',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const RulesScreen()),
            ),
          ),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _refreshCurrent),
          IconButton(icon: const Icon(Icons.logout), onPressed: Api.instance.logout),
        ],
        bottom: TabBar(
          controller: _tab,
          isScrollable: true,
          tabs: const [
            Tab(text: 'Aprobaciones', icon: Icon(Icons.fact_check)),
            Tab(text: 'Tareas', icon: Icon(Icons.list_alt)),
            Tab(text: 'Historial', icon: Icon(Icons.history)),
            Tab(text: 'Conducta', icon: Icon(Icons.gavel)),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tab,
        children: [_approvalsTab(), _templatesTab(), _historyTab(), _conductTab()],
      ),
      floatingActionButton: AnimatedBuilder(
        animation: _tab,
        builder: (context, _) => _tab.index == 1
            ? FloatingActionButton(
                onPressed: () => _editTemplate(),
                child: const Icon(Icons.add),
              )
            : const SizedBox.shrink(),
      ),
    );
  }

  // ---- Tabs ----------------------------------------------------------------

  Widget _approvalsTab() {
    return RefreshIndicator(
      onRefresh: () async => safeSet(() {
        _pendingF = _econ.pendingApprovals();
        _redemptionsF = _econ.pendingRedemptions();
      }),
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          FutureBuilder<List<RedemptionView>>(
            future: _redemptionsF,
            builder: (context, snap) {
              final items = snap.data ?? [];
              if (items.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text('Solicitudes de juego',
                        style: Theme.of(context).textTheme.titleSmall),
                  ),
                  ...items.map(_redemptionCard),
                  const Divider(height: 24),
                ],
              );
            },
          ),
          FutureBuilder<List<PendingTaskView>>(
            future: _pendingF,
            builder: (context, snap) {
              if (snap.hasError) {
                return Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(describeError(snap.error!)),
                );
              }
              if (!snap.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final items = snap.data!;
              if (items.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('Nada pendiente por aprobar 🎉')),
                );
              }
              return Column(children: items.map(_taskApprovalCard).toList());
            },
          ),
        ],
      ),
    );
  }

  Widget _taskApprovalCard(PendingTaskView t) {
    return Card(
      child: ListTile(
        leading: t.evidenceUrl != null
            ? const Icon(Icons.photo)
            : const Icon(Icons.checklist),
        title: Text(t.title),
        subtitle: Text('${t.estimatedMinutes} min · ${tierLabel(t.tier)}'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(onPressed: () => _reject(t), child: const Text('Rechazar')),
            FilledButton(onPressed: () => _openApproval(t), child: const Text('Calificar')),
          ],
        ),
      ),
    );
  }

  Widget _redemptionCard(RedemptionView r) {
    return Card(
      color: Theme.of(context).colorScheme.tertiaryContainer,
      child: ListTile(
        leading: const Icon(Icons.videogame_asset),
        title: Text('${r.childName} pide jugar ${r.minutes} min'),
        subtitle: Text(formatDateTime(r.createdAt)),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(onPressed: () => _rejectRedemption(r), child: const Text('No')),
            FilledButton(onPressed: () => _approveRedemption(r), child: const Text('Sí')),
          ],
        ),
      ),
    );
  }

  Widget _templatesTab() {
    return RefreshIndicator(
      onRefresh: () async => safeSet(() => _templatesF = _econ.templates()),
      child: FutureBuilder<List<TemplateView>>(
        future: _templatesF,
        builder: (context, snap) {
          if (snap.hasError) return _errorList(snap.error!);
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final items = snap.data!;
          if (items.isEmpty) return _emptyList('Crea la primera tarea con +');
          return ListView(
            padding: const EdgeInsets.all(12),
            children: items
                .map((t) {
                  final periodicity = periodicityLabel(t.maxPerDay, t.allowedWeekdays);
                  return Card(
                    child: ListTile(
                      title: Text(t.title),
                      subtitle: Text('${t.estimatedMinutes} min · ${tierLabel(t.tier)}'
                          '${t.requiresEvidence ? ' · 📷' : ''}'
                          '${periodicity.isNotEmpty ? ' · $periodicity' : ''}'),
                      trailing: const Icon(Icons.edit),
                      onTap: () => _editTemplate(existing: t),
                    ),
                  );
                })
                .toList(),
          );
        },
      ),
    );
  }

  Widget _historyTab() {
    _ledgerF ??= _loadLedger();
    return Column(
      children: [
        ledgerFilterChips(_histFilter, (f) => safeSet(() => _histFilter = f)),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async => safeSet(() => _ledgerF = _loadLedger()),
            child: FutureBuilder<List<LedgerView>>(
              future: _ledgerF,
              builder: (context, snap) {
                if (snap.hasError) return _errorList(snap.error!);
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final items = applyLedgerFilter(snap.data!, _histFilter);
                if (items.isEmpty) return _emptyList('Sin movimientos');
                return ListView(
                  padding: const EdgeInsets.all(12),
                  children: items.map(ledgerTile).toList(),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _conductTab() {
    _needApprovalF ??= _econ.redemptionsNeedApproval();
    return RefreshIndicator(
      onRefresh: () async => safeSet(() {
        _childrenF = _econ.children();
        _needApprovalF = _econ.redemptionsNeedApproval();
      }),
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          FutureBuilder<bool>(
            future: _needApprovalF,
            builder: (context, snap) {
              final val = snap.data ?? false;
              return Card(
                color: Theme.of(context).colorScheme.secondaryContainer,
                child: SwitchListTile(
                  title: const Text('Canjes requieren tu aprobación'),
                  subtitle: const Text(
                      'Si está activo, el niño pide jugar y tú apruebas antes.'),
                  value: val,
                  onChanged: !snap.hasData
                      ? null
                      : (v) async {
                          final messenger = ScaffoldMessenger.of(context);
                          try {
                            await _econ.setRedemptionsNeedApproval(v);
                            if (mounted) {
                              safeSet(() =>
                                  _needApprovalF = _econ.redemptionsNeedApproval());
                            }
                          } catch (e) {
                            messenger.showSnackBar(SnackBar(
                              content: Text(describeError(e)),
                              backgroundColor: Colors.red.shade700,
                            ));
                          }
                        },
                ),
              );
            },
          ),
          const Divider(height: 24),
          FutureBuilder<List<MemberView>>(
            future: _childrenF,
            builder: (context, snap) {
              if (snap.hasError) {
                return Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(describeError(snap.error!)),
                );
              }
              if (!snap.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final kids = snap.data!;
              if (kids.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('Sin niños en la familia')),
                );
              }
              return Column(
                children: kids.map((k) {
                  return Card(
                    child: SwitchListTile(
                      title: Text(k.name),
                      subtitle:
                          const Text('Pausar el juego hoy (sin quitar puntos)'),
                      value: k.holdActive,
                      onChanged: (v) async {
                        final messenger = ScaffoldMessenger.of(context);
                        try {
                          await _econ.setConductHold(childUid: k.uid, active: v);
                          if (mounted) {
                            safeSet(() => _childrenF = _econ.children());
                          }
                        } catch (e) {
                          messenger.showSnackBar(SnackBar(
                            content: Text(describeError(e)),
                            backgroundColor: Colors.red.shade700,
                          ));
                        }
                      },
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _errorList(Object error) => ListView(children: [
        Padding(padding: const EdgeInsets.all(24), child: Text(describeError(error))),
      ]);

  Widget _emptyList(String msg) => ListView(children: [
        Padding(padding: const EdgeInsets.all(32), child: Center(child: Text(msg))),
      ]);
}
