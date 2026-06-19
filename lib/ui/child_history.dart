import 'package:flutter/material.dart';

import '../services/economy_service.dart';
import 'ledger_tile.dart';
import 'ui_util.dart';

/// Historial del niño: cuánto ganó por cada tarea, el comentario del papá, y
/// sus canjes de tiempo de juego.
class ChildHistory extends StatefulWidget {
  const ChildHistory({super.key});

  @override
  State<ChildHistory> createState() => _ChildHistoryState();
}

class _ChildHistoryState extends State<ChildHistory> with SafeState<ChildHistory> {
  final EconomyService _econ = EconomyService();
  late Future<List<LedgerView>> _future;
  LedgerFilter _filter = LedgerFilter.all;

  @override
  void initState() {
    super.initState();
    _future = _econ.ledger();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mi historial')),
      body: Column(
        children: [
          ledgerFilterChips(_filter, (f) => safeSet(() => _filter = f)),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async => safeSet(() => _future = _econ.ledger()),
              child: FutureBuilder<List<LedgerView>>(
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
                  final items = applyLedgerFilter(snap.data!, _filter);
                  if (items.isEmpty) {
                    return ListView(children: const [
                      Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Nada aquí todavía'))),
                    ]);
                  }
                  return ListView(
                    padding: const EdgeInsets.all(12),
                    children: items.map(ledgerTile).toList(),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
