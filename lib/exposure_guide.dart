import 'dart:math' as math;

/// Exposition automatique pour filmer une télé ou un écran (demande du
/// 03/12/2026 : « améliore la détection du texte »).
///
/// Une télé éclaire : quand la caméra règle sa lumière sur toute la pièce, la
/// zone des sous-titres est souvent brûlée (tout blanc) et les sous-titres
/// blancs s'y perdent. D'après la lumière mesurée dans la zone jaune :
/// - zone trop claire (moyenne > 185 sur 255, ou plus de 30 % de pixels presque
///   blancs) deux images de suite → compensation baissée de 0,5 IL (pas
///   en dessous de −3) ;
/// - zone sombre (moyenne < 55, presque rien de blanc) alors que la
///   compensation est négative → remontée de 0,5 IL, jamais au-dessus de 0 ;
/// - au plus un changement toutes les 1,5 s, pour ne pas faire clignoter.
/// Inactif dès que l'utilisateur règle la luminosité à la main.
class ExposureGuide {
  ExposureGuide({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  static const double step = 0.5;
  static const double floor = -3.0;
  static const Duration every = Duration(milliseconds: 1500);

  int _bright = 0;
  int _dark = 0;
  DateTime? _lastChange;

  void reset() {
    _bright = 0;
    _dark = 0;
    _lastChange = null;
  }

  /// Nouvelle compensation d'exposition (IL), ou null s'il n'y a rien à changer.
  double? next({
    required double mean,
    required double clipped,
    required double current,
    required double min,
    required double max,
  }) {
    if (max <= min) return null;
    final tooBright = mean > 185 || clipped > 0.30;
    final tooDark = mean < 55 && clipped < 0.04 && current < 0;
    _bright = tooBright ? _bright + 1 : 0;
    _dark = tooDark ? _dark + 1 : 0;
    final now = _clock();
    if (_lastChange != null && now.difference(_lastChange!) < every) return null;
    double? target;
    if (_bright >= 2) {
      target = math.max(current - step, math.max(min, floor));
    } else if (_dark >= 2) {
      target = math.min(current + step, math.min(max, 0.0));
    }
    if (target == null || (target - current).abs() < 0.01) return null;
    _lastChange = now;
    _bright = 0;
    _dark = 0;
    return target;
  }
}
