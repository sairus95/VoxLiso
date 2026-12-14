import 'dart:math' as math;

/// Vitesse automatique : la voix accélère un peu quand elle prend du retard
/// sur les sous-titres, puis revient doucement à la vitesse choisie.
///
/// Le retard se mesure au début de chaque phrase : c'est le texte des
/// sous-titres suivants déjà arrivés et pas encore dits ([waitingChars]).
/// Les répliques d'un même sous-titre ne comptent pas comme du retard.
class RatePacer {
  RatePacer({this.maxBoost = 0.4, this.rushBoost = 0.4});

  /// Accélération pour un sous-titre de deux lignes en attente : 0.4 = +40 %.
  final double maxBoost;

  /// Accélération en plus quand le retard dépasse [fullChars] (jusqu'à
  /// [rushChars]) : mieux vaut une voix un peu plus rapide un moment que des
  /// phrases sautées. 0.4 : jusqu'à +80 % en tout (v1.0.87 ; +60 % avant,
  /// la voix décrochait encore dans les scènes rapides).
  final double rushBoost;

  /// En dessous, pas d'accélération (une ou deux syllabes d'avance, c'est normal).
  static const int startChars = 5;

  /// Retard (en caractères) qui donne l'accélération maximale :
  /// environ un sous-titre de deux lignes en attente.
  static const int fullChars = 80;

  /// Retard qui donne l'accélération la plus forte ([maxBoost] + [rushBoost]).
  static const int rushChars = 220;

  /// Montée et descente maximales d'une phrase à l'autre (pas d'à-coups).
  static const double maxRise = 0.3;
  static const double maxFall = 0.1;

  double _factor = 1.0;

  /// Multiplicateur actuel de la vitesse (1.0 = vitesse choisie).
  double get factor => _factor;

  /// Sous-titre long (en caractères) à partir duquel la voix accélère dès
  /// le début, et longueur qui donne [ownBoost] (deux longues lignes).
  static const int ownStart = 60;
  static const int ownFull = 140;
  static const double ownBoost = 0.35;

  /// Multiplicateur pour la phrase qui commence. [ownChars] : texte du
  /// sous-titre en cours encore à dire ; [floor] : vitesse qu'il faut au moins
  /// pour suivre le rythme du film ([PaceModel.factor]).
  ///
  /// Retour du 14/12/2026 : « quand les phrases sont trop longues,
  /// l'application ne suit pas ». Avant, la voix n'accélérait qu'une fois un
  /// sous-titre suivant arrivé, donc trop tard pour une longue phrase, dite
  /// en entier à la vitesse normale.
  double next(int waitingChars, {int ownChars = 0, double floor = 1.0}) {
    final lag = ((waitingChars - startChars) / (fullChars - startChars)).clamp(0.0, 1.0);
    final rush = ((waitingChars - fullChars) / (rushChars - fullChars)).clamp(0.0, 1.0);
    final own = ((ownChars - ownStart) / (ownFull - ownStart)).clamp(0.0, 1.0);
    final target = math.max(
      math.max(1.0 + maxBoost * lag + rushBoost * rush, 1.0 + ownBoost * own),
      floor,
    );
    final f = target >= _factor
        ? math.min(target, _factor + maxRise)
        : math.max(target, _factor - maxFall);
    // Par pas de 5 % : la vitesse ne change pas à chaque phrase pour rien.
    // (borné avant d'arrondir : 1,0 + 0,4 + 0,2 vaut 1,5999… en virgule flottante)
    _factor = ((f.clamp(1.0, 1.0 + maxBoost + rushBoost) * 20).round() / 20).toDouble();
    return _factor;
  }

  void reset() => _factor = 1.0;
}

/// Rythme du film et vitesse de la voix, appris pendant la lecture
/// (14/12/2026, « quand les phrases sont trop longues, l'application ne
/// suit pas ») :
/// - rythme des sous-titres : caractères d'un sous-titre divisés par le temps
///   jusqu'à l'apparition du suivant (dialogue continu : entre 0,8 et 8 s) ;
/// - vitesse de la voix : caractères dits par seconde, ramenés à la vitesse
///   choisie (phrases de 12 caractères ou plus) ;
/// - [factor] : ce qu'il faut pour dire chaque sous-titre avant le suivant
///   (+5 % de marge), entre 1 et 1,6.
class PaceModel {
  double? _filmCps;
  double? _voiceCps;
  DateTime? _lastAppeared;
  int _lastChars = 0;

  double? get filmCps => _filmCps;
  double? get voiceCps => _voiceCps;

  static double _ema(double? old, double v, double a) => old == null ? v : old + a * (v - old);

  /// Un sous-titre de [chars] caractères est apparu à [at].
  void arrived(int chars, DateTime at) {
    final last = _lastAppeared;
    if (last != null && _lastChars >= 10) {
      final gap = at.difference(last).inMilliseconds / 1000;
      if (gap >= 0.8 && gap <= 8) _filmCps = _ema(_filmCps, (_lastChars / gap).clamp(4.0, 40.0), 0.25);
    }
    _lastAppeared = at;
    _lastChars = chars;
  }

  /// [chars] caractères dits en [took], à [factor] fois la vitesse choisie.
  void spoken(int chars, Duration took, double factor) {
    final s = took.inMilliseconds / 1000;
    if (chars < 12 || s < 0.4 || factor <= 0) return;
    _voiceCps = _ema(_voiceCps, (chars / s / factor).clamp(5.0, 40.0), 0.3);
  }

  /// Multiplicateur de vitesse qu'il faut au moins pour suivre le film.
  double get factor {
    final f = _filmCps, v = _voiceCps;
    if (f == null || v == null) return 1.0;
    return (f / v * 1.05).clamp(1.0, 1.6).toDouble();
  }

  void reset() {
    _filmCps = null;
    _voiceCps = null;
    _lastAppeared = null;
    _lastChars = 0;
  }
}
