import 'dart:convert';
import 'dart:math' as math;

import 'reading_pipeline.dart';
import 'reading_vote.dart';
import 'spell_fixer.dart';

/// Évolution de l'IA sur le téléphone (01/12/2026) : rien n'est envoyé.
///
/// Pour chaque **session** (une lecture, du bouton « Lire » à « Arrêter » ;
/// une lecture relancée moins de [AiStats.resumeGap] après continue la même
/// session), VoxLiso retient :
/// - la part de **mots reconnus** parmi les mots dits (mots de la langue ou
///   mots appris) : elle monte quand l'IA apprend les noms et répare mieux ;
/// - les **réparations** de l'IA, par type : erreurs apprises, bouts de
///   phrase, corrections mot par mot avec le contexte ;
/// - les **mots appris**, et ceux **oubliés parce qu'ils étaient faux**
///   (contredits par les lectures ou signalés « Mal lu ») : les erreurs de
///   l'IA elle-même ;
/// - les sous-titres signalés « Mal lu ».
/// Les sessions sont regroupées par semaine (du lundi au dimanche).
///
/// Jusqu'au 19/12/2026, c'était par « film » : une lecture d'au moins 10
/// sous-titres. Demande de l'utilisateur (19/12, 22 h 18) : « pour
/// l'évaluation de l'IA, fais par session et non par film » (il joue à des jeux
/// vidéo ; des parties coupées en petites lectures n'étaient jamais comptées).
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
  int sessionCount = 0, subtitles = 0, words = 0, known = 0, repairs = 0;
  int learned = 0, forgotten = 0, misreads = 0;

  double get knownPercent => words == 0 ? 0 : 100 * known / words;
  double get repairsPer100 => subtitles == 0 ? 0 : 100 * repairs / subtitles;
  double get misreadPercent => subtitles == 0 ? 0 : 100 * misreads / subtitles;

  void add(AiSession s) {
    sessionCount++;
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

  /// Sessions gardées (les plus anciennes oubliées d'abord).
  static const int maxSessions = 300;

  /// Une session compte dès son 1er sous-titre dit (avant le 19/12/2026 : un
  /// « film » demandait 10 sous-titres).
  static const int minSubtitles = 1;

  /// Une lecture relancée dans ce délai continue la session précédente
  /// (téléphone verrouillé, application quittée : en mode caméra la lecture
  /// s'arrête) ; aussi le délai pour reprendre une session interrompue par la
  /// fermeture de l'application (07/12/2026).
  static const Duration resumeGap = Duration(minutes: 15);

  final List<AiSession> sessions = [];
  AiSession? _current;

  /// Session en cours au dernier enregistrement d'une lecture précédente :
  /// déjà dans [sessions] ; reprise par [resumeSession] ou [startSession].
  AiSession? _paused;
  int _learnedAtStart = 0, _forgottenAtStart = 0;

  /// Mots appris / oubliés déjà comptés dans la session reprise.
  int _learnedBefore = 0, _forgottenBefore = 0;

  bool get running => _current != null;

  /// Depuis l'ouverture de l'application (non enregistré) : sous-titres dits,
  /// et ceux comptés dans une session. Si le 1er avance sans le 2nd, la
  /// session n'a pas démarré (diagnostic affiché dans « Évolution de l'IA »).
  int spoken = 0, counted = 0;

  /// État de la lecture et de l'apprentissage, écrit par l'écran de lecture.
  String status = '';

  /// Session en cours (affichée en direct dans « Évolution de l'IA »).
  AiSession? get current => _current;

  /// Début d'une lecture ; [learnedTotal] et [forgottenTotal] : compteurs de l'IA.
  ///
  /// Une session encore ouverte (lecture précédente pas terminée proprement)
  /// est d'abord gardée telle qu'elle était à son dernier enregistrement. Si
  /// la dernière session s'est terminée il y a moins de [resumeGap], elle
  /// continue ; sinon une nouvelle commence.
  void startSession(DateTime now, {int learnedTotal = 0, int forgottenTotal = 0}) {
    final open = _current;
    _current = null;
    if (open != null) _keep(open);
    _paused = null;
    _learnedAtStart = learnedTotal;
    _forgottenAtStart = forgottenTotal;
    final last = sessions.isEmpty ? null : sessions.last;
    final gap = last == null ? null : now.difference(last.end);
    if (last != null && !gap!.isNegative && gap <= resumeGap) {
      sessions.removeLast();
      _current = last;
      _learnedBefore = last.learned;
      _forgottenBefore = last.forgotten;
      return;
    }
    _current = AiSession(start: now);
    _learnedBefore = _forgottenBefore = 0;
  }

  /// Lecture qui continue après la réouverture de l'application : la session
  /// interrompue continue (si elle date de moins de [resumeGap]), sinon une
  /// nouvelle session commence.
  void resumeSession(DateTime now, {int learnedTotal = 0, int forgottenTotal = 0}) {
    final p = _paused;
    if (_current != null) return;
    if (p == null || now.difference(p.end) > resumeGap) {
      startSession(now, learnedTotal: learnedTotal, forgottenTotal: forgottenTotal);
      return;
    }
    sessions.remove(p);
    _paused = null;
    _current = p;
    _learnedAtStart = learnedTotal;
    _forgottenAtStart = forgottenTotal;
    _learnedBefore = p.learned;
    _forgottenBefore = p.forgotten;
  }

  /// Met à jour la session en cours (fin, mots appris et oubliés) avant de
  /// l'enregistrer : une session interrompue n'est pas perdue.
  void checkpoint(DateTime now, {int learnedTotal = 0, int forgottenTotal = 0}) {
    final s = _current;
    if (s == null) return;
    s.end = now;
    s.learned = _learnedBefore + math.max(0, learnedTotal - _learnedAtStart);
    s.forgotten = _forgottenBefore + math.max(0, forgottenTotal - _forgottenAtStart);
  }

  void _keep(AiSession s) {
    if (s.subtitles < minSubtitles) return;
    sessions.add(s);
    if (sessions.length > maxSessions) sessions.removeRange(0, sessions.length - maxSessions);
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

  /// Fin d'une lecture : la session est gardée si au moins un sous-titre a
  /// été dit.
  AiSession? endSession(DateTime now, {int learnedTotal = 0, int forgottenTotal = 0}) {
    checkpoint(now, learnedTotal: learnedTotal, forgottenTotal: forgottenTotal);
    final s = _current;
    _current = null;
    if (s == null || s.subtitles < minSubtitles) return null;
    _keep(s);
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
  /// précédente qui a des sessions.
  String summary({DateTime? now}) {
    final ws = weeks(count: 8, now: now);
    final cur = ws.last;
    if (sessions.isEmpty) {
      return 'Pas encore de session mesurée. Lancez une lecture : '
          'VoxLiso mesurera les mots reconnus et le travail de l\'IA.';
    }
    final prev =
        ws.sublist(0, ws.length - 1).lastWhere((w) => w.sessionCount > 0, orElse: () => AiWeek(cur.monday));
    if (cur.sessionCount == 0) {
      final last = ws.lastWhere((w) => w.sessionCount > 0, orElse: () => cur);
      if (last.sessionCount == 0) return 'Pas de session ces 8 dernières semaines.';
      return 'Pas encore de session cette semaine. Dernière semaine mesurée : ${_pc(last.knownPercent)} '
          'de mots reconnus, ${last.repairs} réparation(s), ${last.learned} mot(s) appris, '
          '${last.forgotten} oublié(s).';
    }
    final b = StringBuffer('Cette semaine : ${cur.sessionCount} session(s), ${_pc(cur.knownPercent)} de mots reconnus');
    if (prev.sessionCount > 0) {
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

  /// Sessions, et la session en cours (appeler [checkpoint] avant).
  String encode() => jsonEncode({
        'version': 1,
        'sessions': [for (final s in sessions) s.toJson()],
        if (_current != null) 'current': _current!.toJson(),
      });

  /// Relit les sessions ; un texte illisible donne des statistiques vides.
  static AiStats decode(String? text) {
    final st = AiStats();
    if (text == null || text.isEmpty) return st;
    try {
      final data = jsonDecode(text) as Map<String, dynamic>;
      for (final j in data['sessions'] as List? ?? const []) {
        final s = AiSession.fromJson(j);
        if (s != null) st.sessions.add(s);
      }
      // Lecture courte gardée par la v1.1.035 (moins de 10 sous-titres) : une
      // session comme les autres maintenant.
      final p = AiSession.fromJson(data['pending']);
      if (p != null && p.subtitles >= minSubtitles) st.sessions.add(p);
      // Session en cours quand l'application s'est fermée : gardée, et reprise
      // si la lecture continue.
      final c = AiSession.fromJson(data['current']);
      if (c != null && c.subtitles >= minSubtitles) {
        st.sessions.add(c);
        st._paused = c;
      }
      st.sessions.sort((a, b) => a.start.compareTo(b.start));
      if (st.sessions.length > maxSessions) st.sessions.removeRange(0, st.sessions.length - maxSessions);
    } catch (_) {
      st.sessions.clear();
      st._paused = null;
    }
    return st;
  }
}
