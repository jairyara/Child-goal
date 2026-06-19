import 'package:flutter/material.dart';

import '../services/economy_service.dart';
import 'ui_util.dart';

enum LedgerFilter { all, earns, spends }

List<LedgerView> applyLedgerFilter(List<LedgerView> items, LedgerFilter f) {
  switch (f) {
    case LedgerFilter.all:
      return items;
    case LedgerFilter.earns:
      return items.where((e) => e.isEarn).toList();
    case LedgerFilter.spends:
      return items.where((e) => !e.isEarn).toList();
  }
}

/// Chips para filtrar el historial.
Widget ledgerFilterChips(LedgerFilter current, ValueChanged<LedgerFilter> onChanged) {
  Widget chip(LedgerFilter f, String label) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: ChoiceChip(
          label: Text(label),
          selected: current == f,
          onSelected: (_) => onChanged(f),
        ),
      );
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        chip(LedgerFilter.all, 'Todos'),
        chip(LedgerFilter.earns, 'Ganancias'),
        chip(LedgerFilter.spends, 'Canjes'),
      ],
    ),
  );
}

/// Fila de historial reutilizable (padre y niño): ganancia con feedback, o canje.
Widget ledgerTile(LedgerView e) {
  if (e.isEarn) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.arrow_upward, color: Colors.green),
        title: Text(e.title ?? 'Tarea'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${formatDateTime(e.at)} · ${qualityLabel(e.quality)}'),
            if (e.feedback != null && e.feedback!.isNotEmpty)
              Text('💬 ${e.feedback}',
                  style: const TextStyle(fontStyle: FontStyle.italic)),
          ],
        ),
        trailing: Text('+${e.points}',
            style: const TextStyle(
                color: Colors.green, fontWeight: FontWeight.bold)),
      ),
    );
  }
  return Card(
    child: ListTile(
      leading: const Icon(Icons.videogame_asset, color: Colors.deepPurple),
      title: Text('Canje de juego · ${e.gameMinutes ?? 0} min'),
      subtitle: Text(formatDateTime(e.at)),
      trailing: Text('${e.points}',
          style: const TextStyle(
              color: Colors.deepPurple, fontWeight: FontWeight.bold)),
    ),
  );
}
