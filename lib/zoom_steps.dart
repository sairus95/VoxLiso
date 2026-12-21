import 'dart:math' as math;

/// Boutons « − » et « + » du zoom (21/12/2026 : « dans le zoom, mets un bouton
/// plus, moins et la barre de réglage »).

/// Pas des boutons : un demi-zoom (×1 → ×1,5 → ×2…). La barre avance, elle, par
/// quarts (×1,25).
const double kZoomStep = 0.5;

/// Zoom suivant ([direction] > 0 : « + », < 0 : « − ») : le prochain multiple de
/// [step] (×1,3 → « + » ×1,5, « − » ×1), borné à [min]–[max].
double nextZoom(double current, double min, double max, int direction, {double step = kZoomStep}) {
  if (max <= min) return min;
  const eps = 1e-6;
  final double next = direction > 0
      ? ((current / step + eps).floorToDouble() + 1) * step
      : ((current / step - eps).ceilToDouble() - 1) * step;
  return math.min(max, math.max(min, next));
}

/// « ×1,5 », « ×2 », « ×2,25 » (virgule française, sans zéros inutiles).
String zoomLabel(double z) {
  var t = z.toStringAsFixed(2);
  t = t.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return '×${t.replaceAll('.', ',')}';
}
