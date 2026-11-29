import 'dart:convert';
import 'dart:math' as math;

/// Liste de mots appris, à partager entre téléphones (29/11/2026 : « commençons
/// par export import, construit pour un serveur dans le futur »).
///
/// Ce fichier ne dépend pas de Flutter : le même code servira à l'outil de
/// fusion (`tool/merge_word_packs.dart`) et plus tard à un serveur.
///
/// ## Format (fichier JSON `voxliso-mots-AAAA-MM-JJ.json`)
///
/// ```json
/// {
///   "format": "voxliso-words",
///   "version": 1,
///   "source": "3f9c…",            // identifiant anonyme et aléatoire de l'installation
///   "app": "1.0.110",
///   "created": "2026-11-29",
///   "sources": 1,                  // nombre de téléphones (fusion : plus de 1)
///   "langs": {
///     "fr": {
///       "words": {"arya": 5},      // mot -> confirmations (fusion : téléphones)
///       "fixes": {"rnaison": ["maison", 3]},  // mal lu -> [bon mot, fois]
///       "rejected": ["carnion"]    // mots oubliés ou contredits sur ce téléphone
///     }
///   }
/// }
/// ```
///
/// - Seulement des **mots isolés** : jamais de phrase, ni de suite de mots
///   (elles diraient ce que la personne a regardé), ni d'identifiant du téléphone.
/// - `source` est tiré au hasard une fois par installation (et de nouveau après
///   « Tout oublier ») : il sert seulement à compter les téléphones différents
///   quand on fusionne des listes ([merge]).
/// - Un champ inconnu est ignoré : les versions suivantes pourront en ajouter.
///   Une `version` plus grande que [version] est refusée.
class WordPack {
  WordPack({
    required this.source,
    this.app = '',
    this.created = '',
    this.sources = 1,
    Map<String, LangPack>? langs,
  }) : langs = langs ?? {};

  static const String format = 'voxliso-words';
  static const int version = 1;

  /// Limites : un fichier plus gros, ou plus de mots, est refusé ou coupé.
  static const int maxBytes = 2 * 1024 * 1024;
  static const int maxWordsPerLang = 5000;
  static const int maxFixesPerLang = 2000;
  static const int maxRejectedPerLang = 2000;

  final String source;
  final String app;
  final String created;

  /// Nombre de téléphones dont viennent ces mots (1 pour un export).
  final int sources;

  /// Code de langue (« fr ») -> mots de cette langue.
  final Map<String, LangPack> langs;

  bool get isEmpty => langs.values.every((l) => l.isEmpty);
  int get wordCount => langs.values.fold(0, (n, l) => n + l.words.length);
  int get fixCount => langs.values.fold(0, (n, l) => n + l.fixes.length);

  /// Identifiant anonyme : 32 chiffres hexadécimaux tirés au hasard.
  static String newSource([math.Random? random]) {
    final r = random ?? math.Random.secure();
    return [for (var i = 0; i < 16; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  }

  static final RegExp _lang = RegExp(r'^[a-z]{2,3}$');
  static final RegExp _letters = RegExp(r'^\p{Ll}+$', unicode: true);
  static final RegExp _source = RegExp(r'^[0-9a-f]{8,64}$');

  /// Mot acceptable dans une liste : minuscules, lettres seulement, 3 à 24 lettres.
  static bool validWord(String w) {
    final n = w.runes.length;
    return n >= 3 && n <= 24 && _letters.hasMatch(w);
  }

  Map<String, dynamic> toJson() => {
        'format': format,
        'version': version,
        'source': source,
        'app': app,
        'created': created,
        'sources': sources,
        'langs': {
          for (final e in langs.entries)
            if (!e.value.isEmpty) e.key: e.value.toJson(),
        },
      };

  String encode() => const JsonEncoder.withIndent(' ').convert(toJson());

  /// Lit une liste. Lève une [FormatException] (message en français) si ce
  /// n'est pas une liste de mots VoxLiso ; les mots mal formés sont ignorés.
  static WordPack parse(String text) {
    if (text.length > maxBytes) {
      throw const FormatException('Fichier trop gros pour une liste de mots.');
    }
    Object? data;
    try {
      data = jsonDecode(text);
    } on FormatException {
      throw const FormatException("Ce fichier n'est pas une liste de mots VoxLiso.");
    }
    if (data is! Map<String, dynamic> || data['format'] != format) {
      throw const FormatException("Ce fichier n'est pas une liste de mots VoxLiso.");
    }
    final v = data['version'];
    if (v is! int || v < 1) {
      throw const FormatException("Ce fichier n'est pas une liste de mots VoxLiso.");
    }
    if (v > version) {
      throw const FormatException(
          'Cette liste vient d\'une version plus récente de VoxLiso : mettez à jour l\'application.');
    }
    final src = data['source'];
    final langs = <String, LangPack>{};
    final rawLangs = data['langs'];
    if (rawLangs is Map<String, dynamic>) {
      rawLangs.forEach((code, value) {
        if (!_lang.hasMatch(code) || value is! Map<String, dynamic>) return;
        final l = LangPack._fromJson(value);
        if (!l.isEmpty) langs[code] = l;
      });
    }
    final n = data['sources'];
    return WordPack(
      source: src is String && _source.hasMatch(src) ? src : '',
      app: data['app'] is String ? (data['app'] as String) : '',
      created: data['created'] is String ? (data['created'] as String) : '',
      sources: n is int && n >= 0 ? n : 1,
      langs: langs,
    );
  }

  /// Lit plusieurs listes : une liste seule, un tableau de listes, ou ce que
  /// renvoie le relais (`{"format":"voxliso-words-export","packs":[…]}`).
  /// Les listes illisibles sont ignorées.
  static List<WordPack> parseMany(String text) {
    Object? data;
    try {
      data = jsonDecode(text);
    } on FormatException {
      throw const FormatException("Ce fichier n'est pas une liste de mots VoxLiso.");
    }
    final items = data is List
        ? data
        : data is Map<String, dynamic> && data['packs'] is List
            ? data['packs'] as List
            : [data];
    final out = <WordPack>[];
    for (final item in items) {
      try {
        out.add(parse(jsonEncode(item)));
      } on FormatException {
        // liste illisible : ignorée
      }
    }
    return out;
  }

  /// Même contenu (mots, erreurs, rejets, nombre de téléphones), date mise à part.
  bool sameContent(WordPack other) {
    final a = toJson()..remove('created');
    final b = other.toJson()..remove('created');
    return jsonEncode(a) == jsonEncode(b);
  }

  /// Fusionne des listes de plusieurs téléphones (ce que fera le serveur).
  ///
  /// Les listes d'un même téléphone (même `source`, ou sans `source`) ne
  /// comptent qu'une fois. Un mot est gardé s'il vient d'au moins
  /// [minSources] téléphones, et si moins de la moitié autant l'ont rejeté.
  /// Une erreur de lecture est gardée si [minSources] téléphones donnent le
  /// même bon mot (le plus donné l'emporte). Dans le résultat, la valeur d'un
  /// mot ou d'une erreur est le **nombre de téléphones**.
  static WordPack merge(List<WordPack> packs, {int minSources = 2, String created = ''}) {
    // Un téléphone = une source ; une liste sans source compte à part.
    final bySource = <String, List<WordPack>>{};
    var anonymous = 0;
    for (final p in packs) {
      final key = p.source.isEmpty ? '#${anonymous++}' : p.source;
      bySource.putIfAbsent(key, () => []).add(p);
    }
    final accept = <String, Map<String, int>>{};
    final reject = <String, Map<String, int>>{};
    final fixVotes = <String, Map<String, Map<String, int>>>{};
    for (final group in bySource.values) {
      final seenWords = <String, Set<String>>{};
      final seenRejected = <String, Set<String>>{};
      final seenFixes = <String, Map<String, String>>{};
      for (final p in group) {
        p.langs.forEach((lang, l) {
          seenWords.putIfAbsent(lang, () => {}).addAll(l.words.keys);
          seenRejected.putIfAbsent(lang, () => {}).addAll(l.rejected);
          final f = seenFixes.putIfAbsent(lang, () => {});
          l.fixes.forEach((from, fix) => f[from] = fix.$1);
        });
      }
      seenWords.forEach((lang, ws) {
        final a = accept.putIfAbsent(lang, () => {});
        for (final w in ws) {
          a[w] = (a[w] ?? 0) + 1;
        }
      });
      seenRejected.forEach((lang, ws) {
        final r = reject.putIfAbsent(lang, () => {});
        for (final w in ws) {
          r[w] = (r[w] ?? 0) + 1;
        }
      });
      seenFixes.forEach((lang, fs) {
        final votes = fixVotes.putIfAbsent(lang, () => {});
        fs.forEach((from, to) {
          final v = votes.putIfAbsent(from, () => {});
          v[to] = (v[to] ?? 0) + 1;
        });
      });
    }
    final out = <String, LangPack>{};
    final langCodes = {...accept.keys, ...fixVotes.keys};
    for (final lang in langCodes) {
      final l = LangPack();
      (accept[lang] ?? const {}).forEach((w, n) {
        final r = reject[lang]?[w] ?? 0;
        if (n >= minSources && r * 2 < n) l.words[w] = n;
      });
      (fixVotes[lang] ?? const {}).forEach((from, votes) {
        if (l.words.containsKey(from)) return; // ce « mauvais » mot est un vrai mot
        String? best;
        var bestN = 0;
        votes.forEach((to, n) {
          if (n > bestN) {
            best = to;
            bestN = n;
          }
        });
        if (best != null && bestN >= minSources) l.fixes[from] = (best!, bestN);
      });
      for (final w in reject[lang]?.keys ?? const <String>[]) {
        if (!l.words.containsKey(w)) l.rejected.add(w);
      }
      if (!l.isEmpty) out[lang] = l;
    }
    return WordPack(source: '', created: created, sources: bySource.length, langs: out);
  }
}

/// Mots d'une langue dans une [WordPack].
class LangPack {
  LangPack();

  /// Mot -> confirmations (export) ou téléphones (fusion).
  final Map<String, int> words = {};

  /// Mot mal lu -> (bon mot, fois ou téléphones).
  final Map<String, (String, int)> fixes = {};

  /// Mots oubliés ou contredits : servent à écarter les mots faux lors d'une fusion.
  final Set<String> rejected = {};

  bool get isEmpty => words.isEmpty && fixes.isEmpty && rejected.isEmpty;

  Map<String, dynamic> toJson() => {
        'words': words,
        'fixes': {for (final e in fixes.entries) e.key: [e.value.$1, e.value.$2]},
        'rejected': rejected.toList(),
      };

  static int _count(Object? v) => v is int && v > 0 ? v : 1;

  static LangPack _fromJson(Map<String, dynamic> j) {
    final l = LangPack();
    final words = j['words'];
    if (words is Map<String, dynamic>) {
      for (final e in words.entries) {
        if (l.words.length >= WordPack.maxWordsPerLang) break;
        if (WordPack.validWord(e.key)) l.words[e.key] = _count(e.value);
      }
    }
    final fixes = j['fixes'];
    if (fixes is Map<String, dynamic>) {
      for (final e in fixes.entries) {
        if (l.fixes.length >= WordPack.maxFixesPerLang) break;
        final v = e.value;
        if (v is! List || v.isEmpty || v[0] is! String) continue;
        final to = v[0] as String;
        if (!WordPack.validWord(e.key) || !WordPack.validWord(to) || to == e.key) continue;
        l.fixes[e.key] = (to, _count(v.length > 1 ? v[1] : null));
      }
    }
    final rejected = j['rejected'];
    if (rejected is List) {
      for (final w in rejected) {
        if (l.rejected.length >= WordPack.maxRejectedPerLang) break;
        if (w is String && WordPack.validWord(w)) l.rejected.add(w);
      }
    }
    return l;
  }
}
