import 'dart:math' as math;

import 'languages.dart' show isCjkRune, isHangulRune;
import 'reading_vote.dart';
import 'spell_fixer.dart' show WordList;
import 'text_tools.dart';

/// Mots d'une seule lettre des langues lues (« a », « à », « y », « o », « e »…).
const Set<String> _oneLetterWords = {'a', 'à', 'á', 'y', 'o', 'ó', 'e', 'é', 'è', 'u', 'i', 'ô'};
final RegExp _notLetter = RegExp(r"[^\p{L}]", unicode: true);

/// Lecture en miettes : trois lettres seules ou plus à la suite (« J e n e »),
/// ou beaucoup de lettres isolées qui ne sont pas des mots (« Je s ais p »).
/// Arrive quand le sous-titre change pendant la prise de vue (fondu, deux
/// sous-titres mêlés) ; une voix l'épellerait lettre par lettre. Les
/// initiales (« J. R. R. Tolkien ») et le chinois, japonais, coréen ne
/// comptent pas.
bool looksFragmented(String text) {
  if (text.runes.any((r) => isCjkRune(r) || isHangulRune(r))) return false;
  var tokens = 0, run = 0, maxRun = 0, stray = 0;
  for (final raw in text.split(RegExp(r'\s+'))) {
    final letters = raw.replaceAll(_notLetter, '');
    if (letters.isEmpty) continue;
    tokens++;
    final initial = letters.length == 1 && raw.contains('.') && letters != letters.toLowerCase();
    if (letters.length == 1 && !initial && !raw.contains("'") && !raw.contains('’')) {
      run++;
      maxRun = math.max(maxRun, run);
      if (!_oneLetterWords.contains(letters.toLowerCase())) stray++;
    } else {
      run = 0;
    }
  }
  if (tokens < 2) return false;
  return maxRun >= 3 || (stray >= 2 && stray >= tokens * 0.3);
}

/// Un sous-titre déjà dit, et la dernière image où il a été vu.
class _Said {
  _Said(this.norm, this.seen, this.seenAt);
  String norm;
  int seen;
  DateTime seenAt;
}

class _Token {
  _Token(this.original, this.normalized);
  final String original;
  final String normalized;
}

/// Décide QUAND un sous-titre doit être lu, à partir des lectures
/// successives de l'OCR (plusieurs par seconde).
///
/// Problèmes réglés ici :
/// - un sous-titre reste affiché 2 à 5 secondes : il ne doit être dit qu'une
///   fois, même si l'OCR le relit avec de petites erreurs différentes ;
/// - une image floue peut donner une lecture fausse : on attend que la même
///   lecture revienne [stableFrames] fois avant de parler ;
/// - les sous-titres « en direct » (journal TV) défilent mot à mot ou ligne
///   par ligne : on ne lit que la partie nouvelle ;
/// - chaque lecture peut contenir des lettres mal lues : toutes les lectures
///   du sous-titre (images successives, lecture renforcée) sont comparées
///   mot à mot ([ReadingVote]) et, si elles ne sont pas d'accord, on attend
///   une image de plus pour départager.
class SubtitleTracker {
  SubtitleTracker({this.stableFrames = 2, this.blankFramesToForget = 6});

  /// Nombre de lectures concordantes avant de parler.
  int stableFrames;

  /// Après autant d'images sans texte, on oublie ce qui a déjà été dit
  /// (un même sous-titre pourra donc être relu plus tard).
  final int blankFramesToForget;

  static const double _sameReading = 0.80;
  static const double _alreadySaid = 0.80;

  /// Un sous-titre déjà dit n'est ignoré que s'il revient peu après avoir été
  /// vu (≈ 3 s) : c'est alors le même, relu après un reflet ou un passage
  /// devant l'écran. Plus tard, c'est une nouvelle réplique (« Non. » … « Non. »).
  static const int repeatWindow = 9;

  /// … et au plus 3 s : sur un téléphone lent (0,8 s par image), 9 images
  /// faisaient 7 s, et une réplique courte redite (« Allez ! ») était sautée
  /// (retour du 06/12/2026, GTA 6 : « souvent l'application loupe des phrases »).
  static const Duration repeatTime = Duration(seconds: 3);

  /// Horloge (remplaçable dans les tests).
  DateTime Function() clock = DateTime.now;

  /// Sous-titres vus trop peu de temps et jamais dits (diagnostic).
  int missed = 0;

  /// Fin d'un sous-titre déjà dit apparue après coup (2e ligne, fin de phrase
  /// qui s'affiche) : dite quand la lecture allongée est revue une 2e fois.
  String? _tailNorm;
  int _tailCount = 0;

  /// Plus longue suite d'images vides depuis la dernière fois qu'on a vu le
  /// dernier sous-titre dit. Tant qu'elle reste sous 3 (≈ 1 à 2 s), il est
  /// toujours à l'écran : jamais redit, même longtemps après (image figée,
  /// jeu en pause ; retour du 10/12/2026 : « si l'image est fixe, il faut que
  /// l'application lise une fois les sous-titres, là elle ne s'arrête pas »).
  int _lastShownGap = 0;
  static const int _minOverlapWords = 3;
  static const int _historySize = 4;
  static const int _maxReadings = 10;
  static const int _blankEndsRolling = 3;

  /// Dictionnaire de la langue en cours (ou null), pour départager les lectures.
  WordList? Function()? dictionary;

  /// Suites de mots apprises de la langue en cours (ou null), pour départager
  /// deux lectures qui sont toutes deux de vrais mots.
  WordContext? Function()? context;

  /// Toutes les lectures du dernier sous-titre entier rendu (pour apprendre
  /// ses mots, voir `WordLearner`).
  List<OcrReading> lastReadings = const [];

  /// Sous-titre net (tous ses mots connus, lecture sûre) : dit dès la 1re
  /// image, sans attendre [stableFrames] images ni une image de plus en cas de
  /// désaccord (« temps réel », 27/11/2026). Activé par VoxLiso sauf en
  /// réactivité « Stable ».
  bool fastClean = false;

  /// Moment où le dernier sous-titre dit est apparu (1re image où il a été vu).
  DateTime? lastAppearedAt;

  DateTime _firstSeen = DateTime.now();

  /// Le sous-titre en cours est prêt alors qu'un précédent vient d'être dit
  /// par le même appel : à prendre aussitôt avec [takeReady].
  bool _readyNext = false;

  /// Lecture en miettes revue d'image en image ([looksFragmented]) : ignorée,
  /// sauf si elle revient pareille 3 images de suite.
  String? _fragNorm;
  int _fragCount = 0;

  /// Si les lectures ne sont pas d'accord, attendre une image de plus avant de parler.
  bool waitOnDoubt = true;

  /// Le dernier texte rendu par [push] est le sous-titre entier (et non la
  /// fin d'un sous-titre en direct qui défile).
  bool lastWasFull = true;

  /// Numéro du dernier sous-titre dit en entier (voir [takeFinished]).
  int emitted = 0;

  /// Sous-titres dits qui viennent de disparaître, avec toutes leurs lectures,
  /// y compris celles vues après qu'ils ont été dits (07/12/2026) : un
  /// sous-titre dit dès sa 1re image n'a qu'une lecture, trop peu pour
  /// apprendre un mot ; l'apprentissage attend qu'il disparaisse.
  final List<({int id, List<OcrReading> readings})> _finished = [];

  /// Sous-titres finis depuis le dernier appel (au plus 8 gardés).
  List<({int id, List<OcrReading> readings})> takeFinished() {
    final out = List.of(_finished);
    _finished.clear();
    return out;
  }

  /// Le sous-titre en cours est fini (lecture arrêtée) : voir [takeFinished].
  void finishCurrent() => _finish();

  void _finish() {
    if (!_candidateDone || _readings.isEmpty) return;
    if (_finished.isNotEmpty && _finished.last.id == emitted) return;
    _finished.add((id: emitted, readings: List.unmodifiable(_readings)));
    if (_finished.length > 8) _finished.removeAt(0);
  }

  /// Sous-titre entier (toutes lectures combinées) du dernier texte rendu.
  String lastFull = '';

  String? _candidate;
  String _candidateNorm = '';
  int _count = 0;
  bool _candidateDone = false;
  bool _waited = false;
  final List<OcrReading> _readings = [];
  int _blank = 0;
  final List<_Said> _history = [];
  List<String> _lastWords = const [];
  int _frame = 0;

  /// Image du dernier texte rendu, et sous-titre en cours dit dès sa 1re image
  /// (il peut encore être en train d'apparaître : la fin sera dite à part).
  int _lastEmitFrame = -100;
  bool _saidAtFirstSight = false;

  /// Entrée de l'historique du sous-titre affiché en ce moment.
  _Said? _shown;

  void reset() {
    _tailNorm = null;
    _tailCount = 0;
    _lastShownGap = 0;
    _fragNorm = null;
    _fragCount = 0;
    _readyNext = false;
    _saidAtFirstSight = false;
    _lastEmitFrame = -100;
    lastReadings = const [];
    _candidate = null;
    _candidateNorm = '';
    _count = 0;
    _candidateDone = false;
    _waited = false;
    _readings.clear();
    _finished.clear();
    _blank = 0;
    _history.clear();
    _lastWords = const [];
    _shown = null;
  }

  /// Donne la lecture de l'image courante (texte nettoyé, éventuellement vide),
  /// avec la confiance de ses mots et d'éventuelles autres lectures de la même
  /// image ([alternatives] : lecture renforcée).
  /// Renvoie le texte à dire maintenant, ou `null` s'il n'y a rien à dire.
  String? push(
    String text, {
    Map<String, double> confidence = const {},
    List<OcrReading> alternatives = const [],
  }) {
    final norm = normalizeForCompare(text);
    _readyNext = false;
    if (looksFragmented(text)) {
      if (_fragNorm != null && similarity(norm, _fragNorm!) >= 0.8) {
        _fragCount++;
      } else {
        _fragNorm = norm;
        _fragCount = 1;
      }
      // Image de transition (fondu, deux sous-titres mêlés) : on attend la suivante.
      if (_fragCount < 3) return null;
    } else {
      _fragNorm = null;
      _fragCount = 0;
    }
    _frame++;

    if (norm.replaceAll(' ', '').length < 2) {
      // Le sous-titre a disparu pendant qu'on départageait : on le dit quand même.
      // Vu une seule fois (sous-titre bref) : dit à la 2e image vide, pas à la
      // 1re (simple reflet ou image floue au milieu d'un sous-titre).
      final pending = _takePending(briefOk: _blank >= 1);
      _blank++;
      if (_blank > _lastShownGap) _lastShownGap = _blank;
      if (_blank >= 2) {
        if (pending == null) _countMissed(null);
        _finish();
        _candidate = null;
        _candidateNorm = '';
        _count = 0;
        _candidateDone = false;
        _readings.clear();
      }
      // Écran vide depuis 1 s : le sous-titre suivant est un nouveau sous-titre,
      // pas la suite d'un sous-titre en direct qui défile (sinon, s'il commence
      // par les derniers mots du précédent, son début serait sauté).
      if (_blank >= _blankEndsRolling) _lastWords = const [];
      if (_blank >= blankFramesToForget) {
        _history.clear();
        _lastWords = const [];
      }
      return pending;
    }
    _blank = 0;

    String? pending;
    if (_candidate != null && similarity(norm, _candidateNorm) >= _sameReading) {
      _count++;
      // Toujours affiché : il reste « vu à l'instant ».
      if (_candidateDone) {
        _shown?.seen = _frame;
        _shown?.seenAt = clock();
        if (_shown != null && _history.isNotEmpty && identical(_shown, _history.last)) {
          _lastShownGap = 0;
        }
      }
      // Dit dès sa 1re image, il s'est allongé à l'image suivante (il finissait
      // d'apparaître) : sa fin est dite aussi.
      if (_candidateDone && _saidAtFirstSight && _count == 2 && norm.length > _candidateNorm.length) {
        _saidAtFirstSight = false;
        final tail = _grownTail(text, norm);
        if (tail != null) return tail;
      } else if (_candidateDone && _extendsSaid(norm, _lastWords.join(' '))) {
        // Plus tard, la fin est apparue (2e ligne, fin de phrase) : dite quand
        // cette lecture allongée est revue, pour ne pas dire un bout de bruit
        // (retour du 10/12/2026 : « l'application écourte la fin des phrases »).
        if (_tailNorm != null && similarity(norm, _tailNorm!) >= 0.8) {
          _tailCount++;
        } else {
          _tailNorm = norm;
          _tailCount = 1;
        }
        if (_tailCount >= 2) {
          _tailNorm = null;
          _tailCount = 0;
          final tail = _grownTail(text, norm);
          if (tail != null) return tail;
        }
      }
      // On garde la lecture la plus complète de ce sous-titre.
      if (norm.length > _candidateNorm.length) {
        _candidate = text;
        _candidateNorm = norm;
      }
    } else {
      // Nouveau sous-titre : le précédent, s'il attendait d'être départagé (ou
      // s'il n'a été vu qu'une fois), est dit d'abord.
      pending = _takePending(briefOk: true, next: norm);
      if (pending == null) _countMissed(norm);
      _finish();
      _firstSeen = clock();
      _saidAtFirstSight = false;
      _tailNorm = null;
      _tailCount = 0;
      _shown = null;
      _candidate = text;
      _candidateNorm = norm;
      _count = 1;
      _candidateDone = false;
      _waited = false;
      _readings.clear();
    }
    // Lectures gardées même après qu'il a été dit : elles servent à apprendre.
    {
      _addReading(OcrReading(text, confidence: confidence, frame: _frame));
      for (final alt in alternatives) {
        final altNorm = normalizeForCompare(alt.text);
        if (altNorm.isNotEmpty && similarity(altNorm, _candidateNorm) >= _sameReading) {
          _addReading(alt.withFrame(_frame));
        }
      }
    }
    if (_candidateDone) return pending;
    var ready = false;
    if (_count >= stableFrames) {
      // Lectures en désaccord : une image de plus pour départager (une seule
      // fois), sauf si le texte retenu est déjà net.
      if (waitOnDoubt && !_waited && !_readingsAgree() && !(fastClean && _cleanNow())) {
        _waited = true;
      } else {
        ready = true;
      }
    } else if (fastClean && _cleanNow()) {
      ready = true; // net dès la 1re image : dit tout de suite
    }
    if (!ready) return pending;
    if (pending != null) {
      // Le précédent vient d'être dit : celui-ci suit aussitôt (takeReady).
      _readyNext = true;
      return pending;
    }
    return _emitCandidate();
  }

  /// Ressemblance qui suffit pour reconnaître le dernier sous-titre resté à
  /// l'écran : 0,7 pour deux longues lectures (5 mots ou plus : l'erreur de
  /// lecture s'y accumule), sinon 0,8 comme d'habitude (« Oui, monsieur. » puis
  /// « Non, monsieur. » restent deux répliques).
  static double _stillSimilarity(String a, String b) =>
      a.split(' ').length >= 5 && b.split(' ').length >= 5 ? 0.7 : _alreadySaid;

  /// [text] (lignes de la zone écartées comme texte fixe) est le dernier
  /// sous-titre dit, toujours à l'écran : il compte comme vu (image figée),
  /// pour ne pas le redire quand le filtre du texte fixe le laisse repasser.
  bool isLastSaid(String text) {
    if (_history.isEmpty) return false;
    final norm = normalizeForCompare(text);
    if (norm.replaceAll(' ', '').length < 2) return false;
    final last = _history.last;
    final same = similarity(norm, last.norm) >= _stillSimilarity(norm, last.norm) ||
        (norm.split(' ').length >= 2 && ' ${last.norm} '.contains(' $norm ')) ||
        (last.norm.split(' ').length >= 2 && ' $norm '.contains(' ${last.norm} '));
    if (!same) return false;
    last.seen = _frame;
    last.seenAt = clock();
    _lastShownGap = 0;
    return true;
  }

  /// Sous-titre prêt à dire juste après celui que [push] vient de renvoyer
  /// (deux sous-titres qui s'enchaînent sur la même image), ou null.
  String? takeReady() {
    if (!_readyNext) return null;
    _readyNext = false;
    if (_candidate == null || _candidateDone) return null;
    return _emitCandidate();
  }

  bool _cleanNow() {
    final dict = dictionary?.call();
    if (dict == null || _readings.isEmpty) return false;
    final text = ReadingVote.combine(_readings, dict: dict, context: context?.call());
    return ReadingVote.looksClean(text, dict, confidences: _readings.first.confidence.values);
  }

  void _addReading(OcrReading r) {
    _readings.add(r);
    if (_readings.length > _maxReadings) _readings.removeAt(0);
  }

  bool _readingsAgree() {
    if (_readings.length < 2) return true;
    final first = normalizeForCompare(_readings.first.text);
    return _readings.every((r) => normalizeForCompare(r.text) == first);
  }

  /// Sous-titre assez vu mais pas encore dit (il attendait d'être départagé),
  /// ou sous-titre bref vu une seule fois mais fait de vrais mots ([briefOk]).
  /// [next] : texte simplifié de l'image suivante.
  String? _takePending({bool briefOk = false, String? next}) {
    if (_candidate == null || _candidateDone) return null;
    if (_count < stableFrames && !(briefOk && _briefButReal(next))) return null;
    return _emitCandidate();
  }

  static final RegExp _word = RegExp(r"[\p{L}'’]+", unicode: true);

  /// Sous-titre affiché trop peu de temps pour être lu deux fois (moins
  /// d'une seconde) : dit quand même si au moins 80 % de ses mots sont dans
  /// le dictionnaire de la langue (sinon c'est sans doute une image floue ou
  /// un reflet). Pas s'il est le début du texte qui suit (sous-titre en train
  /// d'apparaître : il sera dit en entier).
  bool _briefButReal(String? next) {
    if (_count != 1 || stableFrames < 2) return false;
    if (next != null && ' $next '.contains(' $_candidateNorm ')) return false;
    if (_candidateNorm.replaceAll(' ', '').length < 3) return false;
    final dict = dictionary?.call();
    if (dict == null) return false;
    final words = [
      for (final m in _word.allMatches(ReadingVote.withoutSpeakers(_candidate!)))
        if (m.group(0)!.replaceAll(RegExp(r"['’]"), '').length >= 2) m.group(0)!,
    ];
    // Noms des personnages (« Lucia », « Jason ») comptés comme des mots.
    return ReadingVote.mostlyWords(words, dict, 0.8);
  }

  /// Sous-titre en cours abandonné sans avoir été dit : compté (diagnostic),
  /// sauf s'il n'était que le début du texte suivant ou presque vide.
  void _countMissed(String? next) {
    if (_candidate == null || _candidateDone) return;
    if (_candidateNorm.replaceAll(' ', '').length < 4) return;
    if (next != null && ' $next '.contains(' $_candidateNorm ')) return;
    missed++;
  }

  /// Dit le sous-titre en cours : texte obtenu en combinant toutes ses lectures.
  String? _emitCandidate() {
    _candidateDone = true;
    emitted++;
    lastAppearedAt = _firstSeen;
    var text = ReadingVote.combine(_readings, dict: dictionary?.call(), context: context?.call());
    if (normalizeForCompare(text).isEmpty) text = _candidate!;
    // Tiret de dialogue vu par une lecture mais perdu au vote : remis.
    text = restoreParts(text, [for (final r in _readings) r.text]);
    lastReadings = List.unmodifiable(_readings);
    lastFull = text;
    final out = _emit(text, normalizeForCompare(text));
    _saidAtFirstSight = out != null && _count == 1;
    return out;
  }

  String? _emit(String text, String norm) {
    final normWordCount = norm.split(' ').length;
    for (final said in _history) {
      // Le dernier sous-titre dit, resté à l'écran (pas de vrai blanc depuis) :
      // l'image est figée, on ne le redit pas, quel que soit le temps passé.
      final still = identical(said, _history.last) && _lastShownGap < _blankEndsRolling;
      // Le même sous-titre, mais plus long (sa fin est apparue) : pas « déjà
      // dit », seule la suite sera dite plus bas.
      if (still && _extendsSaid(norm, said.norm)) break;
      if (!still) {
        // Vu il y a longtemps : une nouvelle réplique, même si elle lui ressemble.
        if (_frame - said.seen > repeatWindow) continue;
        if (clock().difference(said.seenAt) > repeatTime) continue;
      }
      // Le même sous-titre, ou une partie de lui (ex. une ligne qui disparaît).
      if (similarity(norm, said.norm) >= (still ? _stillSimilarity(norm, said.norm) : _alreadySaid) ||
          (normWordCount >= 3 && ' ${said.norm} '.contains(' $norm '))) {
        said.seen = _frame;
        said.seenAt = clock();
        _shown = said;
        if (identical(said, _history.last)) _lastShownGap = 0;
        return null;
      }
    }

    final tokens = _tokenize(text);
    final words = tokens.map((t) => t.normalized).toList();
    var overlap = _overlap(_lastWords, words);
    // Dit à l'instant (2 mots ou plus), il revient allongé : il était en train
    // d'apparaître, seule la suite est dite (« Je ne » puis « Je ne sais pas »).
    final stillLast = _history.isNotEmpty && _lastShownGap < _blankEndsRolling;
    if (overlap == 0 &&
        (_frame - _lastEmitFrame <= 2 || stillLast) &&
        _startsWith(words, _lastWords)) {
      overlap = _lastWords.length;
    }

    _lastWords = words;
    _lastEmitFrame = _frame;
    final entry = _Said(norm, _frame, clock());
    _history.add(entry);
    _lastShownGap = 0;
    _shown = entry;
    if (_history.length > _historySize) _history.removeAt(0);

    if (overlap > 0) {
      if (overlap >= tokens.length) return null;
      lastWasFull = false;
      return tokens.sublist(overlap).map((t) => t.original).join(' ');
    }
    lastWasFull = true;
    return text;
  }

  /// [norm] commence par tous les mots de [said] (au moins 2) et en a d'autres.
  static bool _extendsSaid(String norm, String said) =>
      _startsWith(norm.split(' '), said.split(' '));

  /// [words] commence par tous les mots de [start] (au moins 2), et en a d'autres.
  static bool _startsWith(List<String> words, List<String> start) {
    if (start.length < 2 || words.length <= start.length) return false;
    for (var i = 0; i < start.length; i++) {
      if (start[i] != words[i] && similarity(start[i], words[i]) < 0.75) return false;
    }
    return true;
  }

  /// Fin d'un sous-titre dit trop tôt, à dire si elle est faite de vrais mots.
  String? _grownTail(String text, String norm) {
    final tokens = _tokenize(text);
    final words = tokens.map((t) => t.normalized).toList();
    if (!_startsWith(words, _lastWords)) return null;
    final tail = tokens.sublist(_lastWords.length).map((t) => t.original).join(' ');
    final dict = dictionary?.call();
    if (dict == null) return null;
    final tailWords = [
      for (final m in _word.allMatches(tail))
        if (m.group(0)!.replaceAll(RegExp(r"['’]"), '').length >= 2) m.group(0)!,
    ];
    // Mots de la langue ou noms (« Lucia »), 70 % au moins.
    if (!ReadingVote.mostlyWords(tailWords, dict, 0.7)) return null;
    _lastWords = words;
    _lastEmitFrame = _frame;
    _shown?.norm = norm;
    _candidate = text;
    _candidateNorm = norm;
    lastWasFull = false;
    lastFull = text;
    lastAppearedAt = _firstSeen;
    return tail;
  }

  static List<_Token> _tokenize(String text) {
    final out = <_Token>[];
    for (final w in text.split(RegExp(r'\s+'))) {
      final n = normalizeForCompare(w);
      if (n.isNotEmpty) out.add(_Token(w, n));
    }
    return out;
  }

  /// Plus grand k tel que les k derniers mots de [prev] correspondent aux
  /// k premiers mots de [cur] (k >= 3), sinon 0.
  static int _overlap(List<String> prev, List<String> cur) {
    final maxK = prev.length < cur.length ? prev.length : cur.length;
    for (var k = maxK; k >= _minOverlapWords; k--) {
      var mismatches = 0;
      final allowed = k ~/ 4;
      for (var i = 0; i < k; i++) {
        final a = prev[prev.length - k + i];
        final b = cur[i];
        if (a != b && similarity(a, b) < 0.75) {
          mismatches++;
          if (mismatches > allowed) break;
        }
      }
      if (mismatches <= allowed) return k;
    }
    return 0;
  }
}
