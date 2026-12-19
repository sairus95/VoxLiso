import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'ai_stats.dart';
import 'languages.dart';

/// Écran « Évolution de l'IA » (01/12/2026) : résumé (lisible et à écouter),
/// graphique des mots reconnus semaine par semaine, tableau des semaines et
/// derniers films. Tout est calculé sur le téléphone ; rien n'est envoyé.
class AiStatsScreen extends StatelessWidget {
  const AiStatsScreen({super.key, required this.stats, this.onSpeak});

  final AiStats stats;

  /// Dit un texte avec la voix de VoxLiso (bouton « Écouter le résumé »).
  final void Function(String text)? onSpeak;

  static String _two(int n) => n.toString().padLeft(2, '0');
  static String _day(DateTime d) => '${_two(d.day)}/${_two(d.month)}';
  static String _pc(double v) => '${v.toStringAsFixed(1).replaceAll('.', ',')} %';

  /// Film en cours, en direct (07/12/2026) : on voit l'IA travailler sans
  /// attendre la fin de la lecture.
  static String _currentText(AiSession f) {
    if (f.subtitles == 0) return 'Lecture en cours : aucun sous-titre dit pour l\'instant.';
    final rest = math.max(0, AiStats.minSubtitles - f.subtitles);
    return 'Depuis ${f.start.hour} h ${_two(f.start.minute)} : ${f.subtitles} sous-titre(s), '
        '${_pc(f.knownPercent)} de mots reconnus. Réparations : ${f.learnedFixes} erreur(s) apprise(s), '
        '${f.phrases} bout(s) de phrase, ${f.corrections} correction(s). '
        'Mots : ${f.learned} appris, ${f.forgotten} oublié(s). ${f.misreads} « Mal lu ».'
        '${rest > 0 ? ' Compté comme un film à partir de ${AiStats.minSubtitles} sous-titres (encore $rest).' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final weeks = stats.weeks();
    final summary = stats.summary();
    final films = stats.sessions.reversed.take(10).toList();
    final measured = weeks.where((w) => w.films > 0).toList();
    final chartLabel = measured.isEmpty
        ? 'Graphique vide : aucun film ces 8 dernières semaines.'
        : 'Mots reconnus par semaine : ${[
            for (final w in measured) 'semaine du ${_day(w.monday)}, ${w.knownPercent.round()} %',
          ].join(' ; ')}.';
    return Scaffold(
      appBar: AppBar(title: const Text('Évolution de l\'IA')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Semantics(
            header: true,
            child: Text(summary, style: theme.textTheme.titleMedium),
          ),
          if (onSpeak != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => onSpeak!(summary),
                icon: const Icon(Icons.volume_up),
                label: const Text('Écouter le résumé'),
              ),
            ),
          if (stats.status.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(stats.status, style: theme.textTheme.bodySmall),
          ],
          if (stats.current != null) ...[
            const SizedBox(height: 16),
            Text('Film en cours', style: theme.textTheme.titleSmall),
            Text(_currentText(stats.current!)),
          ] else if (stats.pending != null) ...[
            const SizedBox(height: 16),
            Text('Lecture courte en attente', style: theme.textTheme.titleSmall),
            Text('${stats.pending!.subtitles} sous-titre(s) le ${_day(stats.pending!.start)} : pas encore un film '
                '(${AiStats.minSubtitles} sous-titres). Si vous relancez la lecture dans les '
                '${AiStats.resumeGap.inMinutes} minutes, elle continue et sera comptée.'),
          ],
          const SizedBox(height: 16),
          Text('Mots reconnus, semaine par semaine', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Semantics(
            label: chartLabel,
            excludeSemantics: true,
            child: SizedBox(
              height: 180,
              child: CustomPaint(
                painter: _WeeksChart(weeks, theme.colorScheme.primary, theme.colorScheme.onSurfaceVariant),
                size: Size.infinite,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Mots reconnus : part des mots dits qui sont des mots de la langue ou des mots appris. '
            'Réparations : erreurs apprises, bouts de phrase et corrections avec le contexte. '
            'Oubliés : mots appris à tort, contredits par les lectures ou signalés « Mal lu ».',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          Text('Semaines', style: theme.textTheme.titleSmall),
          for (final w in weeks.reversed)
            if (w.films > 0)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Semaine du ${_day(w.monday)} : ${_pc(w.knownPercent)} de mots reconnus'),
                subtitle: Text('${w.films} film(s), ${w.subtitles} sous-titres, ${w.repairs} réparation(s) '
                    '(${w.repairsPer100.round()} pour 100), ${w.learned} mot(s) appris, '
                    '${w.forgotten} oublié(s), ${w.misreads} « Mal lu ».'),
              ),
          if (measured.isEmpty) const Text('Aucune semaine mesurée pour l\'instant.'),
          const SizedBox(height: 16),
          Text('Derniers films', style: theme.textTheme.titleSmall),
          if (films.isEmpty) const Text('Aucun film mesuré pour l\'instant.'),
          for (final f in films)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${_day(f.start)} à ${f.start.hour} h ${_two(f.start.minute)}'
                  '${f.mainLang.isEmpty ? '' : ' · ${languageFor(f.mainLang).label}'}'
                  ' · ${math.max(1, f.end.difference(f.start).inMinutes)} min'),
              subtitle: Text('${f.subtitles} sous-titres, ${_pc(f.knownPercent)} de mots reconnus. '
                  'Réparations : ${f.learnedFixes} erreur(s) apprise(s), ${f.phrases} bout(s) de phrase, '
                  '${f.corrections} correction(s). Mots : ${f.learned} appris, ${f.forgotten} oublié(s). '
                  '${f.misreads} « Mal lu ».'),
            ),
        ],
      ),
    );
  }
}

/// Barres des mots reconnus (%) des 8 dernières semaines.
class _WeeksChart extends CustomPainter {
  _WeeksChart(this.weeks, this.color, this.textColor);
  final List<AiWeek> weeks;
  final Color color, textColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (weeks.isEmpty) return;
    const bottom = 22.0, top = 16.0;
    final values = [for (final w in weeks) if (w.films > 0) w.knownPercent];
    final lo = values.isEmpty ? 50.0 : math.max(0.0, (values.reduce(math.min) - 5) ~/ 5 * 5.0);
    const hi = 100.0;
    final h = size.height - bottom - top;
    final slot = size.width / weeks.length;
    final axis = Paint()
      ..color = textColor.withValues(alpha: 0.3)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, top + h), Offset(size.width, top + h), axis);
    void label(String text, Offset at, {double fontSize = 11}) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: TextStyle(color: textColor, fontSize: fontSize)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, at - Offset(tp.width / 2, 0));
    }

    label('${lo.round()} %', Offset(14, top + h - 14), fontSize: 10);
    for (var i = 0; i < weeks.length; i++) {
      final w = weeks[i];
      final cx = slot * (i + 0.5);
      label('${w.monday.day}/${w.monday.month}', Offset(cx, top + h + 4), fontSize: 10);
      if (w.films == 0) continue;
      final v = w.knownPercent.clamp(lo, hi);
      final barH = h * (v - lo) / (hi - lo);
      final rect = Rect.fromLTWH(cx - slot * 0.3, top + h - barH, slot * 0.6, barH);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(4)), Paint()..color = color);
      label('${w.knownPercent.round()}', Offset(cx, rect.top - 14));
    }
  }

  @override
  bool shouldRepaint(_WeeksChart old) => old.weeks != weeks || old.color != color;
}
