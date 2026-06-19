import 'package:flutter/material.dart';

import '../economy/economy.dart';
import 'ui_util.dart';

/// Vista de Reglas: explica la economía leyendo la configuración real, así
/// siempre refleja los valores vigentes.
class RulesScreen extends StatelessWidget {
  const RulesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    const config = EconomyConfig();
    return Scaffold(
      appBar: AppBar(title: const Text('Cómo funciona')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _card(
            context,
            Icons.calculate,
            'Cómo se ganan puntos',
            'Puntos = minutos de la tarea × ${config.basePointsPerEffortMinute} '
                '× dificultad × calidad.\n\n'
                'Los puntos se cambian por tiempo de juego: '
                '${config.pointsPerGameMinute} puntos = 1 minuto de juego.',
          ),
          _card(
            context,
            Icons.star,
            'Calidad (lo decide el adulto al aprobar)',
            'Es una parte de lo que vale la tarea:\n'
                '• Excelente = ${(QualityRating.excellent.factor * 100).round()}%\n'
                '• Ok = ${(QualityRating.ok.factor * 100).round()}%\n'
                '• Mal = ${(QualityRating.poor.factor * 100).round()}%\n\n'
                'Hacerlo bien paga mucho más que hacerlo mal.',
          ),
          _tiersCard(context, config),
          _card(
            context,
            Icons.timer,
            'Límites diarios',
            '• Máximo de juego al día: ${config.dailySpendCapMinutes} minutos.\n'
                '• Máximo guardado (billetera): ${config.walletCapPoints} puntos '
                '(≈ ${config.walletCapPoints ~/ config.pointsPerGameMinute} min de juego).\n'
                '• Máximo por una sola tarea: ${config.perTaskCapPoints} puntos.',
          ),
          _card(
            context,
            Icons.local_fire_department,
            'Racha (constancia)',
            'Por cada día seguido cumpliendo, ganas un +'
                '${(config.streakBonusPerDay * 100).round()}% extra, '
                'hasta +${(config.streakBonusPerDay * config.streakBonusMaxDays * 100).round()}%. '
                'Si fallas un día, la racha vuelve a cero.',
          ),
          _card(
            context,
            Icons.repeat,
            'Cuántas veces por día',
            'Cada tarea se puede hacer un número limitado de veces al día '
                '(por defecto ${config.defaultMaxPerDay}). Algunas tienen su propio '
                'límite y días en que aplican. Cada vez bien hecha paga completo.',
          ),
          _windowsCard(context, config),
          _card(
            context,
            Icons.photo_camera,
            'Evidencia',
            'Algunas tareas piden una foto. Se toma con la cámara y queda marcada '
                'con la fecha y hora. No se puede reusar la misma foto.',
          ),
          _card(
            context,
            Icons.gavel,
            'Conducta',
            'Un adulto puede pausar el juego de un día por mala conducta, '
                'pero NO te quita los puntos que ya ganaste.',
          ),
          _card(
            context,
            Icons.savings,
            'Vencimiento',
            'Por ahora los puntos NO vencen. Lo único es el máximo guardado '
                '(billetera): si llegas al tope, lo que ganes de más se pierde.',
          ),
        ],
      ),
    );
  }

  Widget _tiersCard(BuildContext context, EconomyConfig config) {
    String ratio(double m) {
      final r = 2 / m; // mejor caso (Excelente)
      return r == r.roundToDouble() ? '${r.toInt()}:1' : '${r.toStringAsFixed(2)}:1';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.fitness_center),
              const SizedBox(width: 8),
              Text('Dificultad de la tarea',
                  style: Theme.of(context).textTheme.titleMedium),
            ]),
            const SizedBox(height: 8),
            const Text('Cuanto más difícil, más paga (hecho excelente):'),
            const SizedBox(height: 8),
            ...ComplexityTier.values.map((t) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('${tierLabel(t.name)} (×${t.m})'),
                      Text('hasta ${ratio(t.m)}',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ],
                  ),
                )),
          ],
        ),
      ),
    );
  }

  Widget _windowsCard(BuildContext context, EconomyConfig config) {
    const dayLetters = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];
    String fmt(TimeWindow w) {
      final days = (w.weekdays.toList()..sort()).map((d) => dayLetters[d - 1]).join('');
      return '$days  ${minutesToHHMM(w.startMinuteOfDay)}–${minutesToHHMM(w.endMinuteOfDay)}';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.schedule),
              const SizedBox(width: 8),
              Text('Horario de juego',
                  style: Theme.of(context).textTheme.titleMedium),
            ]),
            const SizedBox(height: 8),
            const Text('Solo se puede jugar en estas franjas:'),
            const SizedBox(height: 4),
            ...config.allowedWindows.map((w) => Text('• ${fmt(w)}')),
          ],
        ),
      ),
    );
  }

  Widget _card(BuildContext context, IconData icon, String title, String body) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title, style: Theme.of(context).textTheme.titleMedium),
              ),
            ]),
            const SizedBox(height: 8),
            Text(body),
          ],
        ),
      ),
    );
  }
}
