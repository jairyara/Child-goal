import 'package:flutter/material.dart';

import '../api/api.dart';
import '../app/session.dart';
import '../economy/models.dart';
import '../services/economy_service.dart';
import '../services/evidence_service.dart';
import 'child_history.dart';
import 'notification_tile.dart';
import 'notifications_screen.dart';
import 'rules_screen.dart';
import 'ui_util.dart';

/// Vista del niño: saldo, canjear tiempo de juego y marcar tareas hechas.
class ChildHome extends StatefulWidget {
  const ChildHome({super.key, required this.session});

  final Session session;

  @override
  State<ChildHome> createState() => _ChildHomeState();
}

class _ChildHomeState extends State<ChildHome> with SafeState<ChildHome> {
  final EconomyService _econ = EconomyService();
  final EvidenceService _evidence = EvidenceService();
  bool _busy = false;

  late Future<int> _balanceF;
  late Future<List<TemplateView>> _templatesF;
  late Future<List<NotificationView>> _notificationsF;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    safeSet(() {
      _balanceF = _econ.walletBalance();
      _templatesF = _econ.templates();
      _notificationsF = _econ.notifications();
    });
  }

  Future<void> _spend(int minutes) async {
    safeSet(() => _busy = true);
    try {
      final r = await _econ.spendGameTime(minutes: minutes);
      if (mounted) {
        showSnack(
          context,
          r.pending
              ? 'Solicitud enviada. Espera la aprobación de papá ⏳'
              : '¡A jugar $minutes min! 🎮',
        );
      }
      _refresh();
    } catch (e) {
      if (mounted) showSnack(context, describeError(e), error: true);
    } finally {
      if (mounted) safeSet(() => _busy = false);
    }
  }

  Future<void> _markDone(TemplateView t) async {
    try {
      CapturedEvidence? evidence;
      if (t.requiresEvidence) {
        evidence = await _evidence.captureForTask(
          type: EvidenceType.values.byName(t.evidenceType),
        );
        if (evidence == null) {
          if (mounted) showSnack(context, 'Foto cancelada', error: true);
          return;
        }
      }
      await _econ.markTaskDone(template: t, evidence: evidence);
      if (mounted) showSnack(context, 'Enviado a aprobación ✅');
    } catch (e) {
      if (mounted) showSnack(context, describeError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mis misiones'),
        actions: [
          IconButton(
            icon: const Icon(Icons.notifications),
            tooltip: 'Novedades',
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const NotificationsScreen()))
                .then((_) => _refresh()),
          ),
          IconButton(
            icon: const Icon(Icons.menu_book),
            tooltip: 'Cómo funciona',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const RulesScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.history),
            tooltip: 'Mi historial',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ChildHistory()),
            ),
          ),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _refresh),
          IconButton(icon: const Icon(Icons.logout), onPressed: Api.instance.logout),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => _refresh(),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _dateBanner(),
            const SizedBox(height: 12),
            _notificationsPreview(),
            _balanceCard(),
            const SizedBox(height: 16),
            Text('Canjear tiempo de juego',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [15, 30, 45].map((m) {
                return ElevatedButton.icon(
                  onPressed: _busy ? null : () => _spend(m),
                  icon: const Icon(Icons.play_arrow),
                  label: Text('$m min'),
                );
              }).toList(),
            ),
            const SizedBox(height: 24),
            Text('Tareas disponibles',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _templatesList(),
          ],
        ),
      ),
    );
  }

  Widget _notificationsPreview() {
    return FutureBuilder<List<NotificationView>>(
      future: _notificationsF,
      builder: (context, snap) {
        final items = (snap.data ?? []).take(3).toList();
        if (items.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 4, left: 4),
              child: Text('Novedades',
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            ...items.map(notificationTile),
            const SizedBox(height: 12),
          ],
        );
      },
    );
  }

  Widget _dateBanner() {
    return Card(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: ListTile(
        leading: const Icon(Icons.calendar_today),
        title: Text('Hoy es ${formatDateLong(DateTime.now())}'),
      ),
    );
  }

  Widget _balanceCard() {
    return Card(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: FutureBuilder<int>(
          future: _balanceF,
          builder: (context, snap) {
            final pts = snap.data ?? 0;
            final minutes = pts ~/ 10; // 10 pts = 1 min de juego
            return Column(
              children: [
                Text('$pts puntos',
                    style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 4),
                Text('≈ $minutes min de juego disponibles'),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _templatesList() {
    return FutureBuilder<List<TemplateView>>(
      future: _templatesF,
      builder: (context, snap) {
        if (snap.hasError) {
          return Text(describeError(snap.error!));
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final items = snap.data!;
        if (items.isEmpty) {
          return const Text('Aún no hay tareas. Pídele a papá que cree una.');
        }
        return Column(
          children: items.map((t) {
            return Card(
              child: ListTile(
                title: Text(t.title),
                subtitle:
                    Text('${t.estimatedMinutes} min · ${tierLabel(t.tier)}'),
                trailing: t.requiresEvidence
                    ? FilledButton.icon(
                        onPressed: () => _markDone(t),
                        icon: const Icon(Icons.photo_camera),
                        label: const Text('Foto'),
                      )
                    : FilledButton(
                        onPressed: () => _markDone(t),
                        child: const Text('Hecho'),
                      ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}
