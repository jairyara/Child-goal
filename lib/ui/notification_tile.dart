import 'package:flutter/material.dart';

import '../services/economy_service.dart';
import 'ui_util.dart';

/// Fila de novedad para el niño (tarea o canje aprobado/rechazado).
Widget notificationTile(NotificationView n) {
  final IconData icon;
  final Color color;
  final String title;

  if (n.isTask) {
    if (n.approved) {
      icon = Icons.check_circle;
      color = Colors.green;
      title = '«${n.title ?? 'Tarea'}» aprobada';
    } else {
      icon = Icons.cancel;
      color = Colors.red;
      title = '«${n.title ?? 'Tarea'}» rechazada';
    }
  } else {
    if (n.approved) {
      icon = Icons.videogame_asset;
      color = Colors.green;
      title = 'Canje de ${n.minutes ?? 0} min aprobado';
    } else {
      icon = Icons.block;
      color = Colors.red;
      title = 'Canje de ${n.minutes ?? 0} min rechazado';
    }
  }

  final subtitleLines = <String>[formatDateTime(n.at)];
  if (n.feedback != null && n.feedback!.isNotEmpty) {
    subtitleLines.add('💬 ${n.feedback}');
  }

  return Card(
    child: ListTile(
      leading: Icon(icon, color: color),
      title: Text(title),
      subtitle: Text(subtitleLines.join('\n')),
      isThreeLine: subtitleLines.length > 1,
      trailing: (n.isTask && n.approved && n.points != null)
          ? Text('+${n.points}',
              style: const TextStyle(
                  color: Colors.green, fontWeight: FontWeight.bold))
          : null,
    ),
  );
}
