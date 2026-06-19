/// Helpers compartidos de UI.
library;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../api/api.dart';

/// setState seguro: ignora si el widget ya se desmontó (evita excepciones tras
/// `await`) y, si se llama durante un build/animación, lo difiere al siguiente
/// frame.
mixin SafeState<T extends StatefulWidget> on State<T> {
  void safeSet(VoidCallback fn) {
    if (!mounted) return;
    // Envuelve fn en un callback que retorna void: si quien llama usa una
    // flecha que devuelve un Future (p.ej. `() => _f = servicio()`), setState
    // no lo recibe directamente y no se queja.
    void apply() {
      if (mounted) {
        setState(() {
          fn(); // cuerpo de bloque: descarta cualquier valor de retorno
        });
      }
    }

    final phase = WidgetsBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.transientCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => apply());
    } else {
      apply();
    }
  }
}

/// Mensaje legible para el usuario a partir de un error. El Worker devuelve el
/// motivo del rechazo del motor en el cuerpo, que ApiException ya extrae.
String describeError(Object e) {
  if (e is ApiException) return e.message;
  return e.toString();
}

void showSnack(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(msg),
      backgroundColor: error ? Colors.red.shade700 : Colors.green.shade700,
    ),
  );
}

/// Etiqueta amigable de la calidad.
String qualityLabel(String? q) {
  switch (q) {
    case 'poor':
      return 'Mal';
    case 'excellent':
      return 'Excelente';
    case 'ok':
      return 'Ok';
    default:
      return q ?? '';
  }
}

String two(int n) => n.toString().padLeft(2, '0');

/// Minutos desde medianoche -> "HH:MM".
String minutesToHHMM(int m) => '${two(m ~/ 60)}:${two(m % 60)}';

const _dayNames = ['L', 'M', 'X', 'J', 'V', 'S', 'D']; // 1..7

/// Resumen de periodicidad: "3x/día · L,M,X,J,V". Vacío si no hay límites.
String periodicityLabel(int maxPerDay, String allowedWeekdays) {
  final parts = <String>[];
  if (maxPerDay > 0) parts.add('${maxPerDay}x/día');
  final days = allowedWeekdays.split(',').where((s) => s.isNotEmpty).toList();
  if (days.isNotEmpty) {
    parts.add(days.map((d) => _dayNames[int.parse(d) - 1]).join(','));
  }
  return parts.join(' · ');
}

/// Fecha/hora corta: dd/mm hh:mm
String formatDateTime(DateTime d) =>
    '${two(d.day)}/${two(d.month)} ${two(d.hour)}:${two(d.minute)}';

const _months = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio',
  'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
];
const _weekdaysLong = [
  'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo',
];

/// Fecha larga en español: "martes 17 de junio"
String formatDateLong(DateTime d) =>
    '${_weekdaysLong[d.weekday - 1]} ${d.day} de ${_months[d.month - 1]}';

/// Etiqueta amigable del nivel de complejidad.
String tierLabel(String tier) {
  switch (tier) {
    case 'maintenance':
      return 'Mantenimiento';
    case 'effortResponsibility':
      return 'Esfuerzo';
    case 'cognitiveMedium':
      return 'Cognitiva media';
    case 'cognitiveHigh':
      return 'Alta cognición';
    case 'routine':
    default:
      return 'Rutinaria';
  }
}
