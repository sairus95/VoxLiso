import 'dart:convert';
import 'dart:math' as math;

import 'reading_pipeline.dart';
import 'reading_vote.dart';
import 'spell_fixer.dart';

/// Évolution de l'IA sur le téléphone (01/12/2026) : rien n'est envoyé.
///
/// Pour chaque « film » (une lecture, du bouton « Lire » à « Arrêter », d'au
/// moins [AiStats.minSubtitles] sous-titres), VoxLiso retient :
/// - la part de **mots reconnus** parmi les mots dits (mots de la langue ou
///   mots appris) : elle monte quand l'IA apprend les noms et répare mieux ;
/// - les **réparations** de l'IA, par type : erreurs apprises, bouts de
///   phrase, corrections mot par mot avec le contexte ;
/// - les **mots appris**, et ceux **oubliés parce qu'ils étaient faux**
///   (contredits par les lectures ou signalés « Mal lu ») : les erreurs de
///   l'IA elle-même ;
/// - les sous-titres signalés « Mal lu ».
/// Les films sont regroupés par semaine (du lundi au dimanche).
class AiSession {
  AiSession({
    required this.start,
    DateTime? end,
    this.subtitles = 0,
    this.words = 0,
    this.known = 0,
    this.learnedFixes = 0,
    this.phrases = 0,
    this.corrections = 0,
    this.learned = 0,
    this.forgotten = 0,
    this.misreads = 0,
    Map<String, int>? langs,
  })  : end = end ?? start,
        langs = langs ?? {};

  final DateTime start;
  DateTime end;
  int subtitles, words, known;
  int learnedFixes, phrases, corrections;
  int learned, forgotten, misreads;

  /// Langue -> sous-titres.
  final Map<String, int> langs;

  int get repairs => learnedFixes + phrases + corrections;
  double get knownPercent => words == 0 ? 0 : 100 * known / words;

  String get mainLang {
    var best = '', n = -1;
    langs.forEach((l, c) {
      if (c > n) {
        best = l;
        n = c;
      }
    });
    return best;
  }

  Map<String, dynamic> toJson() => {
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
        'subtitles': subtitles,
        'words': words,
        'known': known,
        'learnedFixes': learnedFixes,
        'phrases': phrases,
        'corrections': corrections,
        'learned': learned,
        'forgotten': forgotten,
        'misreads': misreads,
        'langs': langs,
      };

  static AiSession? fromJson(Object? j) {
    if (j is! Map<String, dynamic>) return null;
    final start = DateTime.tryParse(j['start'] as String? ?? '');
    if (start == null) return null;
    int n(String k) => (j[k] as num?)?.toInt() ?? 0;
    return AiSession(
      start: start,
      end: DateTime.tryParse(j['end'] as String? ?? '') ?? start,
      subtitles: n('subtitles'),
      words: n('words'),
      known: n('known'),
      learnedFixes: n('learnedFixes'),
      phrases: n('phrases'),
      corrections: n('corrections'),
      learned: n('learned'),
      forgotten: n('forgotten'),
      misreads: n('misreads'),
      langs: {
        for (final e in (j['langs'] as Map<String, dynamic>? ?? const {}).entries)
          if (e.value is num) e.key: (e.value as num).toInt(),
      },
    );
  }
}

/// Une semaine (du lundi au dimanche).
class AiWeek {
  AiWeek(this.monday);
  final DateTime monday;
  int films = 0, subtitles = 0, words = 0, known = 0, repairs = 0;
  int learned = 0, forgotten = 0, misreads = 0;

  double get knownPercent => words == 0 ? 0 : 100 * known / words;
  double get repairsPer100 => subtitles == 0 ? 0 : 100 * repairs / subtitles;
  double get misreadPercent => subtitles == 0 ? 0 : 100 * misreads / subtitles;

  void add(AiSession s) {
    films++;
    subtitles += s.subtitles;
    words += s.words;
    known += s.known;
    repairs += s.repairs;
    learned += s.learned;
    forgotten += s.forgotten;
    misreads += s.misreads;
  }
}

class AiStats {
  AiStats();

  /// Films gardés (les plus anciens oubliés d'abord).
  static const int maxSessions = 300;

  /// Une lecture plus courte n'est pas comptée comme un film.
  static const int minSubtitles = 10;

  /// Film interrompu (application fermée ou arrêtée par le téléphone) repris
  /// si la lecture reprend dans ce délai (07/12/2026).
  static const Duration resumeGap = Duration(minutes: 15);

  final List<AiSession> sessions = [];
  AiSession? _current;

  /// Film en cours au dernier enregistrement d'une lecture précédente : déjà
  /// dans [sessions] s'il a assez de sous-titres ; repris par [resumeSession].
  AiSession? _paused;
  int _learnedAtStart = 0, _forgottenAtStart = 0;

  /// Mots appris / oubliés déjà comptés dans le film repris.
  int _learnedBefore = 0, _forgottenBefore = 0;

  /// Lecture trop courte pour être un film (moins de [minSubtitles]
  /// sous-titres), gardée : la lecture suivante, si elle commence dans les
  /// [resumeGap], la continue (19/12/2026, « aucun film depuis le 14/12 » :
  /// une partie de jeu coupée en petites lectures n'était jamais comptée).
  AiSession? _pending;

  /// Lecture courte en attente (affichée dans « Évolution de l'IA »).
  AiSession? get pending => _pending;

  bool get running => _current != null;

  /// Depuis l'ouverture de l'application (non enregistré) : sous-titres dits,
  /// et ceux comptés dans un film. Si le 1er avance sans le 2nd, le film n'a
  /// pas démarré (diagnostic affiché dans « Évolution de l'IA », 10/12/2026).
  int spoken = 0, counted = 0;

  /// État de la lecture et de l'apprentissage, écrit par l'écran de lecture.
  String status = '';

  /// Film en cours (affiché en direct dans « Évolution de l'IA »).
  AiSession? get current => _current;

  /// Début d'une lecture ; [learnedTotal] et [forgottenTotal] : compteurs de l'IA.
  ///
  /// Un film encore ouvert (lecture précédente pas terminée proprement) est
  /// d'abord terminé et gardé, au lieu d'être remplacé. Une lecture courte
  /// terminée il y a moins de [resumeGap] est continuée.
  void startSession(DateTime now, {int learnedTotal = 0, int forgottenTotal = 0}) {
    if (_current != null) endSession(now, learnedTotal: learnedTotal, forgottenTotal: forgottenTotal);
    _paused = null;
    final p = _pending;
    _pending = null;
    _learnedAtStart = learnedTotal;
    _forgottenAtStart = forgottenTotal;
    final gap = p == null ? null : now.difference(p.end);
    if (p != null && !gap!.isNegative && gap <= resumeGap) {
      _current = p;
      _learnedBefore = p.learned;
      _forgottenBefore = p.forgotten;
      return;
    }
    _current = AiSession(start: now);
    _learnedBefore = _forgottenBefore = 0;
  }

  /// Lecture qui continue après la réouverture de l'application : le film
  /// interrompu continue (s'il date de moins de [resumeGap]), sinon un
  /// nouveau film commence.
  void resumeSession(DateTime now, {int learnedTotal = 0, int forgottenTotal = 0}) {
    final p = _paused;
    if (_current != null) return;
    if (p == null || now.difference(p.end) > resumeGap) {
      startSession(now, learnedTotal: learnedTotal, forgottenTotal: forgottenTotal);
      return;
    }
    sessions.remove(p);
    _paused = null;
    if (identical(_pending, p)) _pending = null;
    _current = p;
    _learnedAtStart = learnedTotal;
    _forgottenAtStart = forgottenTotal;
    _learnedBefore = p.learned;
    _forgottenBefore = p.forgotten;
  }

  /// Met à jour le film en cours (fin, mots appris et oubliés) avant de
  /// l'enregistrer : un film interrompu n'est plus perdu.
  void checkpoint(DateTime now, {int learnedTotal = 0, int forgottenTotal = 0}) {
    final s = _current;
    if (s == null) return;
    s.end = now;
    s.learned = _learnedBefore + math.max(0, learnedTotal - _learnedAtStart);
    s.forgotten = _forgottenBefore + math.max(0, forgottenTotal - _forgottenAtStart);
  }

  static final RegExp _word = RegExp(r"[\p{L}'’]+", unicode: true);

  /// Un sous-titre dit : ses mots reconnus et les réparations ([counts] de
  /// `correctSegments`).
  void addSubtitle({required String said, required String lang, WordList? dict, Map<String, int> counts = const {}}) {
    spoken++;
    final s = _current;
    if (s == null) return;
    counted++;
    s.subtitles++;
    s.langs[lang] = (s.langs[lang] ?? 0) + 1;
    s.learnedFixes += counts[kLearnedFix] ?? 0;
    s.phrases += counts[kPhrase] ?? 0;
    s.corrections += counts[kCorrection] ?? 0;
    if (dict == null) return; // chinois, japonais, coréen : pas de dictionnaire
    for (final m in _word.allMatches(said)) {
      final w = m[0]!;
      if (w.replaceAll(RegExp(r"['’]"), '').length < 2) continue;
      s.words++;
      if (ReadingVote.isKnownWord(w, dict)) s.known++;
    }
  }

  void markMisread() => _current?.misreads++;

  /// Fin d'une lecture : le film est gardé s'il a au moins [minSubtitles]
  /// sous-titres ; sinon il attend d'être continué par la lecture suivante.
  AiSession? endSession(DateTime now, {int learnedTotal = 0, int forgottenTotal = 0}) {
    checkpoint(now, learnedTotal: learnedTotal, forgottenTotal: forgottenTotal);
    final s = _current;
    _current = null;
    if (s == null) return null;
    if (s.subtitles < minSubtitles) {
      if (s.subtitles > 0) _pending = s;
      return null;
    }
    sessions.add(s);
    if (sessions.length > maxSessions) sessions.removeRange(0, sessions.length - maxSessions);
    return s;
  }

  static DateTime mondayOf(DateTime t) {
    return DateTime(t.year, t.month, t.day - (t.weekday - DateTime.monday));
  }

  /// Les [count] dernières semaines (la plus ancienne d'abord), même vides.
  List<AiWeek> weeks({int count = 8, DateTime? now}) {
    final thisMonday = mondayOf(now ?? DateTime.now());
    final out = [
      for (var i = count - 1; i >= 0; i--)
        AiWeek(DateTime(thisMonday.year, thisMonday.month, thisMonday.day - 7 * i)),
    ];
    for (final s in sessions) {
      final m = mondayOf(s.start);
      for (final w in out) {
        if (w.monday == m) w.add(s);
      }
    }
    return out;
  }

  static String _pc(double v) => '${v.round()} %';

  /// Résumé à lire (à l'écran et à voix haute) : cette semaine, comparée à la
  /// précédente qui a des films.
  String summary({DateTime? now}) {
    final ws = weeks(count: 8, now: now);
    final cur = ws.last;
    if (sessions.isEmpty) {
      return 'Pas encore de film mesuré. Lancez une lecture d\'au moins $minSubtitles sous-titres : '
          'VoxLiso mesurera les mots reconnus et le travail de l\'IA.';
    }
    final prev = ws.sublist(0, ws.length - 1).lastWhere((w) => w.films > 0, orElse: () => AiWeek(cur.monday));
    if (cur.films == 0) {
      final last = ws.lastWhere((w) => w.films > 0, orElse: () => cur);
      if (last.films == 0) return 'Pas de film ces 8 dernières semaines.';
      return 'Pas encore de film cette semaine. Dernière semaine mesurée : ${_pc(last.knownPercent)} '
          'de mots reconnus, ${last.repairs} réparation(s), ${last.learned} mot(s) appris, '
          '${last.forgotten} oublié(s).';
    }
    final b = StringBuffer('Cette semaine : ${cur.films} film(s), ${_pc(cur.knownPercent)} de mots reconnus');
    if (prev.films > 0) {
      final d = (cur.knownPercent - prev.knownPercent).round();
      b.write(d == 0
          ? ', comme la semaine précédente'
          : ' (${d > 0 ? '+' : ''}$d point(s) par rapport à la semaine précédente)');
    }
    b.write('. L\'IA a fait ${cur.repairs} réparation(s) '
        '(${cur.repairsPer100.round()} pour 100 sous-titres), appris ${cur.learned} mot(s)');
    b.write(cur.forgotten == 0 ? ', et n\'en a oublié aucun.' : cur.forgotten == 1
        ? ' et en a oublié 1 parce qu\'il était faux.'
        : ' et en a oublié ${cur.forgotten} parce qu\'ils étaient faux.');
    b.write(cur.misreads == 0
        ? ' Aucune lecture signalée.'
        : ' Lectures signalées : ${cur.misreads} (${cur.misreadPercent.toStringAsFixed(1).replaceAll('.', ',')} %).');
    return b.toString();
  }

  /// Films, et le film en cours (appeler [checkpoint] avant).
  String encode() => jsonEncode({
        'version': 1,
        'sessions': [for (final s in sessions) s.toJson()],
        if (_current != null) 'current': _current!.toJson(),
        if (_pending != null) 'pending': _pending!.toJson(),
      });

  /// Relit les films ; un texte illisible donne des statistiques vides.
  static AiStats decode(String? text) {
    final st = AiStats();
    if (text == null || text.isEmpty) return st;
    try {
      final data = jsonDecode(text) as Map<String, dynamic>;
      for (final j in data['sessions'] as List? ?? const []) {
        final s = AiSession.fromJson(j);
        if (s != null) st.sessions.add(s);
      }
      // Film en cours quand l'application s'est fermée : compté comme un film
      // (s'il a assez de sous-titres), ou repris si la lecture continue.
      st._pending = AiSession.fromJson(data['pending']);
      final c = AiSession.fromJson(data['current']);
      if (c != null) {
        st._paused = c;
        if (c.subtitles >= minSubtitles) {
          st.sessions.add(c);
        } else if (c.subtitles > 0) {
          // Lecture courte interrompue : la suivante pourra la continuer.
          st._pending = c;
        }
      }
    } catch (_) {
      st.sessions.clear();
      st._paused = null;
      st._pending = null;
    }
    return st;
  }
}
