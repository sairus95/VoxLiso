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
  ///
  /// v1.1.031 (14/12/2026, « voix trop rapide » sur un jeu vidéo depuis la
  /// v1.1.030) : +15 % au plus (+35 % avant), à partir de 80 caractères.
  static const int ownStart = 80;
  static const int ownFull = 160;
  static const double ownBoost = 0.15;

  /// Accélération la plus forte sans vrai retard (long sous-titre, rythme du
  /// film) : au-delà, la voix avale des mots. Seul un vrai retard (sous-titres
  /// suivants déjà en attente) peut aller plus loin, comme avant la v1.1.030.
  static const double gentleMax = 1.25;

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
    final gentle = math.min(math.max(1.0 + ownBoost * own, floor), gentleMax);
    final target = math.max(1.0 + maxBoost * lag + rushBoost * rush, gentle);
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
///   choisie (phrases de 20 caractères et 0,8 s ou plus) ;
/// - [factor] : ce qu'il faut pour dire chaque sous-titre avant le suivant
///   (+5 % de marge), entre 1 et [maxFactor].
///
/// v1.1.031 (« voix trop rapide », jeu vidéo) : les dialogues d'un jeu vont
/// plus vite que n'importe quelle voix, le facteur restait collé à 1,6 et la
/// voix avalait des mots. Maintenant 1,25 au plus, appliqué seulement quand
/// la voix est vraiment en retard (voir `SpeechService._paceFor`), et la
/// vitesse de la voix est mesurée depuis le vrai début de la parole (avant,
/// le temps de démarrage du moteur la faisait paraître plus lente).
class PaceModel {
  static const double maxFactor = 1.25;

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
    if (chars < 20 || s < 0.8 || factor <= 0) return;
    _voiceCps = _ema(_voiceCps, (chars / s / factor).clamp(5.0, 40.0), 0.3);
  }

  /// Multiplicateur de vitesse qu'il faut au moins pour suivre le film.
  double get factor {
    final f = _filmCps, v = _voiceCps;
    if (f == null || v == null) return 1.0;
    return (f / v * 1.05).clamp(1.0, maxFactor).toDouble();
  }

  void reset() {
    _filmCps = null;
    _voiceCps = null;
    _lastAppeared = null;
    _lastChars = 0;
  }
}
