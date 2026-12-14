import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show DeviceOrientation;

/// Niveau à bulle pour aligner le cadre jaune et la télé (demande du
/// 14/12/2026 : « rajoute un système de niveau à bulle pour aligner le cadre
/// et la télé »).
///
/// Mesure l'inclinaison du téléphone autour de l'axe de la caméra (roulis),
/// d'après l'accéléromètre : 0° quand le bas de l'écran est bien horizontal,
/// donc quand les sous-titres d'une télé droite apparaissent droits.
/// Négatif : le côté droit de l'écran est plus bas ; positif : le côté gauche.

/// Sens « haut » et « droite » de l'écran dans les axes du téléphone (x vers la
/// droite et y vers le haut en portrait).
({double ux, double uy, double rx, double ry}) _axes(DeviceOrientation o) => switch (o) {
      DeviceOrientation.portraitDown => (ux: 0, uy: -1, rx: -1, ry: 0),
      // Téléphone tourné d'un quart de tour vers la gauche : son bord droit est en haut.
      DeviceOrientation.landscapeLeft => (ux: 1, uy: 0, rx: 0, ry: -1),
      DeviceOrientation.landscapeRight => (ux: -1, uy: 0, rx: 0, ry: 1),
      _ => (ux: 0, uy: 1, rx: 1, ry: 0),
    };

/// Roulis en degrés (−180 à 180) d'après l'accéléromètre ([x], [y] en m/s²).
double rollDegrees(double x, double y, DeviceOrientation o) {
  final a = _axes(o);
  final up = x * a.ux + y * a.uy;
  final right = x * a.rx + y * a.ry;
  return math.atan2(right, up) * 180 / math.pi;
}

/// Le téléphone est presque à plat (écran vers le ciel ou le sol) : le roulis
/// ne veut plus rien dire.
bool isFlat(double x, double y, double z) {
  final g = math.sqrt(x * x + y * y + z * z);
  return g > 0 && z.abs() / g > 0.85;
}

/// Bande d'inclinaison : 0 = droit (≤ 1°), 1 = presque (≤ 3°), 2 = penché.
int levelBand(double roll) {
  final r = roll.abs();
  if (r <= 1.0) return 0;
  if (r <= 3.0) return 1;
  return 2;
}

/// Phrase pour le lecteur d'écran et la voix : « Droit », « Penché à droite,
/// 4 degrés »…
String levelText(double roll) {
  if (levelBand(roll) == 0) return 'Droit';
  final deg = roll.abs().round();
  // Côté droit plus bas : penché à droite.
  return 'Penché à ${roll < 0 ? 'droite' : 'gauche'}, $deg degré${deg > 1 ? 's' : ''}';
}

/// Filtre simple pour que la bulle ne tremble pas.
class LevelFilter {
  double? _x, _y, _z;

  ({double x, double y, double z}) add(double x, double y, double z, {double alpha = 0.2}) {
    _x = _x == null ? x : _x! + alpha * (x - _x!);
    _y = _y == null ? y : _y! + alpha * (y - _y!);
    _z = _z == null ? z : _z! + alpha * (z - _z!);
    return (x: _x!, y: _y!, z: _z!);
  }

  void reset() => _x = _y = _z = null;
}

/// Tube du niveau à bulle, en haut de l'image : la bulle part du côté le plus
/// haut, comme un vrai niveau ; verte quand le téléphone est droit.
/// [roll] null : téléphone à plat (message « Redressez le téléphone »).
class LevelBubble extends StatelessWidget {
  const LevelBubble({super.key, required this.roll});

  final double? roll;

  static const double maxAngle = 10;

  @override
  Widget build(BuildContext context) {
    final r = roll;
    final band = r == null ? 2 : levelBand(r);
    final color = switch (band) {
      0 => const Color(0xFF4CD964),
      1 => const Color(0xFFFFC93C),
      _ => const Color(0xFFFF6B5E),
    };
    final label = r == null ? 'Redressez le téléphone' : '${r.abs().toStringAsFixed(1).replaceAll('.', ',')}°';
    return Semantics(
      label: 'Niveau à bulle',
      value: r == null ? 'téléphone à plat' : levelText(r),
      child: ExcludeSemantics(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: 150,
            height: 24,
            child: CustomPaint(painter: _TubePainter(r, color)),
          ),
          const SizedBox(height: 2),
          DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xAA000000),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              child: Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ),
        ]),
      ),
    );
  }
}

class _TubePainter extends CustomPainter {
  _TubePainter(this.roll, this.color);

  final double? roll;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final tube = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.height / 2));
    canvas.drawRRect(tube, Paint()..color = const Color(0xAA000000));
    canvas.drawRRect(
      tube,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color,
    );
    // Repères du milieu : la bulle doit être entre les deux.
    final mid = size.width / 2;
    final half = size.width / 2 - size.height / 2;
    final mark = Paint()
      ..color = Colors.white70
      ..strokeWidth = 1.5;
    // La bulle est entre les deux repères quand le téléphone est droit (≤ 1°).
    final gap = (size.height / 2 - 4) + half / LevelBubble.maxAngle + 2;
    for (final dx in [-gap, gap]) {
      canvas.drawLine(Offset(mid + dx, 3), Offset(mid + dx, size.height - 3), mark);
    }
    final r = roll;
    if (r == null) return;
    // Côté droit plus bas (roulis négatif) : la bulle part à gauche, côté haut.
    final t = (r / LevelBubble.maxAngle).clamp(-1.0, 1.0);
    final center = Offset(mid + t * half, size.height / 2);
    canvas.drawCircle(center, size.height / 2 - 4, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_TubePainter old) => old.roll != roll || old.color != color;
}
