import 'package:flutter/material.dart';

import '../services/economy_service.dart';
import 'notification_tile.dart';
import 'ui_util.dart';

/// Panel de novedades del niño: qué le aprobaron o rechazaron.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen>
    with SafeState<NotificationsScreen> {
  final EconomyService _econ = EconomyService();
  late Future<List<NotificationView>> _future;

  @override
  void initState() {
    super.initState();
    _future = _econ.notifications();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Novedades'),
        actions: [
          IconButton(
            icon: const Icon(Icons.done_all),
            tooltip: 'Marcar como visto',
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              try {
                await _econ.markNotificationsSeen();
                if (mounted) safeSet(() => _future = _econ.notifications());
              } catch (e) {
                messenger.showSnackBar(SnackBar(content: Text(describeError(e))));
              }
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => safeSet(() => _future = _econ.notifications()),
        child: FutureBuilder<List<NotificationView>>(
          future: _future,
          builder: (context, snap) {
            if (snap.hasError) {
              return ListView(children: [
                Padding(padding: const EdgeInsets.all(24), child: Text(describeError(snap.error!))),
              ]);
            }
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final items = snap.data!;
            if (items.isEmpty) {
              return ListView(children: const [
                Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Sin novedades todavía'))),
              ]);
            }
            return ListView(
              padding: const EdgeInsets.all(12),
              children: items.map(notificationTile).toList(),
            );
          },
        ),
      ),
    );
  }
}
