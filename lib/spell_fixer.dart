import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;

import 'apostrophes.dart';
import 'reading_vote.dart' show WordContext;
import 'text_tools.dart';

/// Liste des mots fréquents d'une langue, du plus fréquent au moins fréquent
/// (mots des sous-titres de films, voir assets/dict/LICENCE.md).
class WordList {
  WordList.fromWords(Iterable<String> words) {
    var i = 0;
    for (final w in words) {
      final word = w.trim().toLowerCase();
      if (word.isEmpty || rank.containsKey(word)) continue;
      rank[word] = i;
      // Version sans accents -> mot le plus fréquent (« ecole » -> « école »).
      byNorm.putIfAbsent(_strip(word), () => word);
      i++;
    }
  }

  /// Mot -> rang (0 = le plus fréquent).
  final Map<String, int> rank = {};
  final Map<String, String> byNorm = {};

  bool contains(String lowerWord) => rank.containsKey(lowerWord);

  /// Mots appris sur les films lus (noms des personnages…), ajoutés par
  /// `WordLearner` : ils comptent comme des mots de la langue.
  final Set<String> learned = {};

  /// Rang donné à un mot appris : assez courant pour que la correction
  /// ramène vers lui un mot mal lu (« Herrnione » -> « Hermione »), pas assez
  /// pour l'emporter sur un mot fréquent de la langue.
  static const int learnedRank = 25000;

  /// Rang d'un mot appris pas encore confirmé : il compte comme un mot de la
  /// langue, mais la correction (rang < 30 000) n'y ramène rien.
  static const int provisionalRank = 40000;

  /// Ajoute un mot appris, ou change son rang s'il l'est déjà.
  void addLearned(String word, {int rank = learnedRank}) {
    final w = word.toLowerCase();
    if (w.isEmpty) return;
    if (this.rank.containsKey(w) && !learned.contains(w)) return; // mot de la langue
    this.rank[w] = rank;
    learned.add(w);
    byNorm.putIfAbsent(_strip(w), () => w);
  }

  void removeLearned(String word) {
    final w = word.toLowerCase();
    if (!learned.remove(w)) return;
    rank.remove(w);
    final key = _strip(w);
    if (byNorm[key] == w) byNorm.remove(key);
  }
}

String _strip(String w) => normalizeForCompare(w).replaceAll(' ', '');

/// Confusions typiques de la reconnaissance de texte (dans les deux sens
/// quand c'est utile) : « rn » lu à la place de « m », « 1 » pour « l »…
const List<List<String>> _confusions = [
  ['rn', 'm'], ['m', 'rn'], ['cl', 'd'], ['d', 'cl'], ['vv', 'w'], ['w', 'vv'],
  ['ri', 'n'], ['li', 'h'], ['ii', 'u'], ['nn', 'm'], ['in', 'm'],
  ['1', 'l'], ['1', 'i'], ['|', 'l'], ['|', 'i'], ['0', 'o'], ['5', 's'], ['8', 'b'],
  ['l', 'i'], ['i', 'l'], ['l', 't'], ['t', 'l'], ['c', 'e'], ['e', 'c'],
  ['u', 'v'], ['v', 'u'], ['n', 'h'], ['h', 'n'], ['n', 'u'], ['u', 'n'],
  ['o', 'a'], ['a', 'o'], ['f', 't'], ['t', 'f'], ['i', 'j'], ['j', 'i'],
  // « nême » -> « même » (export de mots appris du 19/12/2026).
  ['n', 'm'], ['m', 'n'],
  // « œ » lu « ce » : « sceur », « cceur », « ceil » -> « soeur », « coeur »,
  // « oeil » (2e export du 19/12/2026 ; le dictionnaire remet « œ »).
  ['ce', 'oe'],
];

/// Confusions sûres pour corriger un mot rare du dictionnaire vers un mot
/// bien plus courant (« fo » -> « to », « bc » -> « be », « weiB » -> « weiß »).
const List<List<String>> _realWordConfusions = [
  ['rn', 'm'], ['m', 'rn'], ['cl', 'd'], ['vv', 'w'], ['li', 'h'], ['ii', 'u'], ['ri', 'n'],
  ['c', 'e'], ['f', 't'], ['l', 'i'], ['i', 'l'], ['b', 'ß'],
];

final RegExp _token = RegExp(r'[\p{L}0-9|]+', unicode: true);
/// « I » (pour « l ») ou « B » (pour « ß ») après une minuscule : « OttoIine »,
/// « weiB » (pas « McDonald » ni « DiCaprio »).
final RegExp _mixedCase = RegExp(r'\p{Ll}[IB]', unicode: true);
final RegExp _hasLetter = RegExp(r'\p{L}', unicode: true);
final RegExp _sentenceEnd = RegExp(r'[.!?…:]\s*$');
final RegExp _noise = RegExp(r'[0-9|]');

/// « s'il te plaît » mal lu : « SHte », « Sh vous », « Sil te », « S1l te »…
/// (l'apostrophe et « il » lus comme un « H », ou l'apostrophe perdue).
final RegExp _silFr = RegExp(
  r"(?<![\p{L}'’])([Ss])(?:[Hh]|['’]?[IilL1|]{2})\s*(?=(?:te|vous)\s+pla)",
  unicode: true,
);
const String _alphabet = 'abcdefghijklmnopqrstuvwxyz';

/// Corrige les mots mal lus par la reconnaissance de texte, avant de les dire
/// ou de les traduire. Ne touche jamais un mot du dictionnaire.
class SpellFixer {
  final Map<String, WordList?> _lists = {};
  final Map<String, Future<WordList?>> _loading = {};

  /// Langues ayant un dictionnaire.
  static const Set<String> languages = {
    'fr', 'de', 'es', 'it', 'en', 'pt', //
    'nl', 'pl', 'ro', 'sv', 'da', 'no', 'fi', 'cs', 'sk', 'hu', 'tr', 'ca', 'hr',
  };

  /// Appelé quand le dictionnaire d'une langue vient d'être chargé (pour y
  /// ajouter les mots appris).
  void Function(String lang, WordList list)? onLoaded;

  /// Dictionnaire déjà chargé (sinon null : appeler [load]).
  WordList? loaded(String lang) => _lists[lang];

  /// Charge (une fois) le dictionnaire d'une langue depuis les fichiers de l'application.
  Future<WordList?> load(String lang) {
    if (!languages.contains(lang)) return Future.value(null);
    if (_lists.containsKey(lang)) return Future.value(_lists[lang]);
    return _loading.putIfAbsent(lang, () async {
      try {
        final data = await rootBundle.load('assets/dict/$lang.txt.gz');
        final text = utf8.decode(gzip.decode(data.buffer.asUint8List()));
        final list = WordList.fromWords(const LineSplitter().convert(text));
        onLoaded?.call(lang, list);
        _lists[lang] = list;
        return list;
      } catch (_) {
        _lists[lang] = null;
        return null;
      }
    });
  }

  /// Corrige [text] avec le dictionnaire [list] ([lang] : expressions
  /// propres à une langue, ex. « s'il te plaît » en français).
  ///
  /// Avec [context] (suites de mots de la langue), quand plusieurs mots
  /// conviennent, celui qui s'enchaîne avec ses voisins est préféré au plus
  /// courant (« je ne sais pss » -> « pas » plutôt que « pis »).
  ///
  /// [substitutions] : une lettre lue pour une autre, hors des confusions
  /// typiques (« bonjoir » -> « bonjour ») ; pas pour juger un mot à apprendre
  /// (un nom, « lucia », ressemble souvent à un mot courant).
  static String fix(String text, WordList list,
      {int maxRank = 30000, String lang = '', WordContext? context, bool substitutions = true}) {
    if (lang == 'fr') text = text.replaceAllMapped(_silFr, (m) => "${m[1]}'il ");
    text = _joinSpacedLetters(text, list, lang);
    text = _rejoin(text, list, maxRank, context);
    final out = StringBuffer();
    final matches = _token.allMatches(text).toList();
    var last = 0;
    String? before, before2;
    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      final gap = text.substring(last, m.start);
      if (_sentenceBreak.hasMatch(gap)) before = before2 = null;
      out.write(gap);
      String? after;
      if (context != null && i + 1 < matches.length) {
        final next = matches[i + 1];
        if (!_sentenceBreak.hasMatch(text.substring(m.end, next.start))) {
          after = _norm(next.group(0)!);
        }
      }
      final fixed = _fixWord(m.group(0)!, list, maxRank,
          atSentenceStart: _startsSentence(text, m.start),
          context: context,
          before2: before2,
          before: before,
          after: after,
          lang: lang,
          substitutions: substitutions);
      out.write(fixed);
      final n = _norm(fixed);
      before2 = n.isEmpty ? null : before;
      before = n.isEmpty ? null : n;
      last = m.end;
    }
    out.write(text.substring(last));
    // Mots recollés ou recoupés ci-dessus (« c e s t » → « cest »), ou
    // laissés par une erreur apprise ou un bout de phrase : élision remise
    // (« c'est »), comme pour le texte lu (`fixPunctuation`).
    return restoreApostrophes(out.toString(), lang: lang, dict: list);
  }

  /// Lettres d'un mot qui se suffisent à elles-mêmes, par langue (« à », « y »).
  static const Map<String, Set<String>> singleLetterWords = {
    'fr': {'a', 'à', 'y', 'ô'},
    'en': {'a', 'i'},
    'es': {'a', 'y', 'o', 'e', 'u'},
    'it': {'a', 'e', 'è', 'o', 'i'},
    'pt': {'a', 'e', 'o', 'é', 'à'},
    'ca': {'a', 'i', 'o', 'e'},
    'ro': {'a', 'o', 'e', 'i', 'ă'},
    'de': <String>{},
  };

  /// Langues où un mot collé peut être coupé en 3 mots ou plus (pas les
  /// langues qui forment des mots composés : allemand, néerlandais, nordiques…).
  static const Set<String> _multiSplitLangs = {'fr', 'en', 'es', 'it', 'pt', 'ca', 'ro'};

  static final RegExp _spacedRun =
      RegExp(r'(?<![\p{L}\p{N}])\p{L}(?: \p{L}){2,}(?![\p{L}\p{N}.])', unicode: true);
  static final RegExp _lowerLetter = RegExp(r'\p{Ll}', unicode: true);

  /// Police aux lettres espacées (19/12/2026, mots « épelés ») : « J e n e
  /// s a i s p a s » est lu lettre par lettre, et la voix épelait. Suite de
  /// 3 lettres seules ou plus (au moins une minuscule, pas seulement des mots
  /// d'une lettre comme « y a à ») recollée et recoupée en mots de la langue ;
  /// laissée telle quelle si aucun découpage ne convient.
  static String _joinSpacedLetters(String text, WordList list, String lang) {
    final singles = singleLetterWords[lang] ?? const <String>{};
    return text.replaceAllMapped(_spacedRun, (m) {
      final run = m[0]!;
      if (!_lowerLetter.hasMatch(run)) return run; // sigle : « F B I »
      final letters = run.split(' ');
      if (letters.every((l) => singles.contains(l.toLowerCase()))) return run;
      final joined = letters.join();
      final words = segment(joined.toLowerCase(), list, singles: singles, maxWords: 12);
      if (words == null) return run;
      final first = joined.substring(0, 1);
      final out = words.join(' ');
      return first != first.toLowerCase() ? out[0].toUpperCase() + out.substring(1) : out;
    });
  }

  /// Meilleur découpage de [lower] en mots du dictionnaire (rang < [maxRank]),
  /// de 2 lettres ou plus sauf [singles], chacun avec une voyelle (« ll »,
  /// « nt » sont dans les listes de sous-titres, pas des mots à dire) ; null
  /// s'il n'y en a pas. Préfère peu de mots, et des mots courants.
  static List<String>? segment(String lower, WordList list,
      {int maxRank = 20000, Set<String> singles = const {}, int maxWords = 6}) {
    final n = lower.length;
    if (n == 0 || n > 80) return null;
    final cost = List<double>.filled(n + 1, double.infinity);
    final from = List<int>.filled(n + 1, -1);
    final word = List<String?>.filled(n + 1, null);
    final count = List<int>.filled(n + 1, 0);
    cost[0] = 0;
    for (var i = 0; i < n; i++) {
      if (cost[i] == double.infinity || count[i] >= maxWords) continue;
      for (var j = i + 1; j <= math.min(n, i + 24); j++) {
        final part = lower.substring(i, j);
        if (part.length == 1 && !singles.contains(part)) continue;
        if (!_segmentVowel.hasMatch(part)) continue;
        final w = list.rank.containsKey(part) ? part : list.byNorm[_strip(part)];
        if (w == null) continue;
        final r = list.rank[w]!;
        if (r >= maxRank) continue;
        final c = cost[i] + math.log(r + 20) + 2.5;
        if (c < cost[j]) {
          cost[j] = c;
          from[j] = i;
          word[j] = w;
          count[j] = count[i] + 1;
        }
      }
    }
    if (cost[n] == double.infinity) return null;
    final out = <String>[];
    for (var j = n; j > 0; j = from[j]) {
      out.add(word[j]!);
    }
    return out.reversed.toList();
  }

  static final RegExp _segmentVowel = RegExp('[aeiouyàâäáãåéèêëíìîïóòôöõúùûüýÿœæăø]');

  static final RegExp _sentenceBreak = RegExp(r'[.!?…]');

  static final RegExp _letters = RegExp(r'\p{L}+', unicode: true);
  static final RegExp _lowerOnly = RegExp(r'^\p{Ll}+$', unicode: true);

  /// Mot coupé en deux par la lecture (03/12/2026) : « hid ing » -> « hiding »,
  /// « n'av ais » -> « n'avais », « Ro drigo » -> « Rodrigo ». Recollé si le mot
  /// entier est un mot courant et qu'un des morceaux n'est pas un mot ; deux
  /// vrais mots (« mai son ») seulement si le mot entier est bien plus courant
  /// et que les deux mots ne s'enchaînent pas d'habitude (« a voir » reste).
  static String _rejoin(String text, WordList list, int maxRank, WordContext? context) {
    String join(String a, String b) {
      final la = a.toLowerCase(), lb = b.toLowerCase();
      final joined = la + lb;
      final w = list.rank.containsKey(joined) ? joined : list.byNorm[_strip(joined)];
      if (w == null) return '$a $b';
      final rw = list.rank[w]!;
      if (rw >= maxRank) return '$a $b';
      final ra = list.rank[la], rb = list.rank[lb];
      if (ra != null && rb != null) {
        final worst = math.max(ra, rb);
        if (context != null) {
          if (context.follows(_norm(la), _norm(lb)) > 0 || rw * 3 >= worst) return '$a $b';
        } else if (rw * 10 >= worst) {
          return '$a $b';
        }
      }
      final first = a.substring(0, 1);
      return first != first.toLowerCase() ? w[0].toUpperCase() + w.substring(1) : w;
    }

    final ms = _letters.allMatches(text).toList();
    final out = StringBuffer();
    var last = 0;
    for (var i = 0; i < ms.length; i++) {
      final m = ms[i];
      if (i + 1 < ms.length) {
        final n = ms[i + 1];
        final a = m[0]!, b = n[0]!;
        final digitBefore = m.start > 0 && _noise.hasMatch(text[m.start - 1]);
        final digitAfter = n.end < text.length && _noise.hasMatch(text[n.end]);
        if (n.start == m.end + 1 &&
            text[m.end] == ' ' &&
            a.length >= 2 &&
            b.length >= 2 &&
            _lowerOnly.hasMatch(b) &&
            !digitBefore &&
            !digitAfter) {
          final joined = join(a, b);
          if (!joined.contains(' ')) {
            out.write(text.substring(last, m.start));
            out.write(joined);
            last = n.end;
            i++;
            continue;
          }
        }
      }
    }
    out.write(text.substring(last));
    return out.toString();
  }

  /// Forme simplifiée d'un mot (comme celles des suites de mots).
  static String _norm(String word) => normalizeForCompare(word);

  static bool _startsSentence(String text, int index) {
    final before = text.substring(0, index).trimRight();
    return before.isEmpty || _sentenceEnd.hasMatch(before) || before.endsWith('-');
  }

  static String _fixWord(String word, WordList list, int maxRank,
      {required bool atSentenceStart,
      WordContext? context,
      String? before2,
      String? before,
      String? after,
      String lang = '',
      bool substitutions = true}) {
    if (!_hasLetter.hasMatch(word)) return word; // nombre
    final lower = word.toLowerCase();
    // Chiffre, « | » ou majuscule au milieu des minuscules (« weiB »,
    // « OttoIine ») : sûrement une erreur de lecture.
    final ocrNoise = _noise.hasMatch(word) || _mixedCase.hasMatch(word);
    // Mots de 2 lettres (03/12/2026) : « sc » -> « se », « n0 » -> « no » par une
    // confusion typique ; un mot de 2 lettres du dictionnaire n'est corrigé que
    // s'il est rare (étape 0 : « fo » -> « to »).
    final short = lower.length == 2;
    if (lower.length < 2) return word;
    final first = word.substring(0, 1);
    final capitalized = first != first.toLowerCase();
    if (short && capitalized && !ocrNoise) return word; // « Jo », « Al »
    final allCaps = word == word.toUpperCase() && word.length > 1;
    // Majuscule au milieu d'une phrase : sans doute un nom propre, on n'y touche
    // pas (sauf erreur de lecture). En allemand, les noms communs ont aussi une
    // majuscule (« Riihe » -> « Ruhe ») : seulement vers un mot courant.
    final germanNoun = lang == 'de' && capitalized && !allCaps && !atSentenceStart && !ocrNoise;
    if (capitalized && !allCaps && !atSentenceStart && !ocrNoise && !germanNoun) return word;

    String? best;
    var bestRank = maxRank; // rang à ne pas dépasser
    var bestScore = double.infinity;

    /// Contexte du mot candidat : 0 sans suite connue, jusqu'à 1 environ.
    double fit(String c) {
      if (context == null || (before == null && after == null)) return 0;
      final n = _norm(c);
      var f = 0.0;
      if (before != null) f += context.follows(before, n);
      if (after != null) f += context.follows(n, after);
      if (before2 != null && before != null) f += context.follows3(before2, before, n);
      return f;
    }

    void consider(String candidate) {
      var c = candidate;
      var r = list.rank[c];
      if (r == null) {
        final viaNorm = list.byNorm[_strip(c)];
        if (viaNorm == null) return;
        c = viaNorm;
        r = list.rank[c]!;
      }
      if (r >= bestRank) return;
      // Un mot qui s'enchaîne avec ses voisins passe devant un mot plus courant.
      final score = r / (1 + 4 * fit(c));
      if (score < bestScore) {
        best = c;
        bestScore = score;
      }
    }

    // 0. Mot du dictionnaire, mais rare (03/12/2026) : « fo » (anglais),
    //    « nao » (portugais), « spat » (allemand) sont des mots de la liste,
    //    sans doute mal lus. Corrigé seulement vers un mot bien plus courant.
    if (list.contains(lower)) {
      if (list.learned.contains(lower) || (capitalized && !atSentenceStart && !ocrNoise)) return word;
      final r0 = list.rank[lower]!;
      if (r0 < 300 && !ocrNoise) return word;
      final hasContext = context != null && (before != null || after != null);
      final own = fit(lower);
      void real(String candidate, {required bool accent}) {
        final c = accent || !list.rank.containsKey(candidate) ? list.byNorm[_strip(candidate)] : candidate;
        if (c == null || c == lower) return;
        final r = list.rank[c]!;
        if (r >= maxRank) return;
        if (ocrNoise) {
          if (r * 5 > r0) return;
        } else if (accent) {
          // Même mot sans ses accents : les suites de mots ne les distinguent pas.
          if (r * 15 > r0) return;
        } else if (hasContext) {
          if (r * 15 > r0 || fit(c) <= own) return;
        } else if (r * 100 > r0) {
          return;
        }
        final score = r / (1 + 4 * fit(c));
        if (score < bestScore) {
          best = c;
          bestScore = score;
        }
      }

      real(lower, accent: true);
      for (final rule in _realWordConfusions) {
        var i = lower.indexOf(rule[0]);
        while (i >= 0) {
          real(lower.substring(0, i) + rule[1] + lower.substring(i + rule[0].length), accent: false);
          i = lower.indexOf(rule[0], i + 1);
        }
      }
      final found = best;
      if (found == null) return word;
      if (allCaps) return found.toUpperCase();
      if (capitalized) return found[0].toUpperCase() + found.substring(1);
      return found;
    }
    if (short || germanNoun) bestRank = math.min(maxRank, short ? 5000 : 10000);

    // 1. Accents oubliés : « ecole » -> « école ».
    consider(lower);
    // 2. Une confusion typique, à n'importe quelle position.
    for (final rule in _confusions) {
      final from = rule[0], to = rule[1];
      var i = lower.indexOf(from);
      while (i >= 0) {
        consider(lower.substring(0, i) + to + lower.substring(i + from.length));
        i = lower.indexOf(from, i + 1);
      }
    }
    // 2 bis. Plusieurs chiffres ou « | » à la place de lettres, ou un chiffre et
    //    une autre confusion (« c0rnrnent », « s1l v0us ») : chaque signe
    //    remplacé par la lettre qu'il imite, puis une confusion de plus.
    //    Pas les nombres écrits (« 1er », « 2e », « 10h », « 4K »).
    if (best == null && ocrNoise && !_numberLike.hasMatch(word)) {
      for (final v in _denoised(word)) {
        consider(v);
        for (final rule in _confusions) {
          var i = v.indexOf(rule[0]);
          while (i >= 0) {
            consider(v.substring(0, i) + rule[1] + v.substring(i + rule[0].length));
            i = v.indexOf(rule[0], i + 1);
          }
        }
      }
    }
    // 3. Une lettre perdue ou en trop (« plaí » -> « plaît ») : mots de 4 lettres
    //    ou plus, et seulement vers un mot courant (rang < 10 000).
    if (best == null && lower.length >= 4 && !germanNoun) {
      final s = _strip(lower);
      final saved = bestRank;
      bestRank = math.min(maxRank, 10000);
      for (var i = 0; i < s.length; i++) {
        consider(s.substring(0, i) + s.substring(i + 1));
      }
      for (var i = 0; i <= s.length; i++) {
        for (final ch in _alphabet.split('')) {
          consider(s.substring(0, i) + ch + s.substring(i));
        }
      }
      // Une lettre lue pour une autre, hors des confusions typiques
      // (« bonjoir » -> « bonjour », « maisom » -> « maison », 19/12/2026) :
      // mots de 5 lettres ou plus, vers un mot courant (rang < 8 000).
      if (best == null && substitutions && s.length >= 5 && (!capitalized || allCaps)) {
        bestRank = math.min(maxRank, 8000);
        for (var i = 0; i < s.length; i++) {
          for (final ch in _alphabet.split('')) {
            if (ch == s[i]) continue;
            consider(s.substring(0, i) + ch + s.substring(i + 1));
          }
        }
      }
      if (best == null) bestRank = saved;
    }
    // 4. Deux mots collés (« sigentimènt » -> « si gentiment ») : deux mots
    //    courants (rang < 20 000) de 2 lettres ou plus.
    //    Un mot à majuscule (en début de phrase) est souvent un prénom
    //    (« Leandro » n'est pas « le andro ») : coupé seulement si les deux
    //    mots s'enchaînent d'habitude, ou sont tous deux très courants.
    if (best == null && lower.length >= 5 && !germanNoun) {
      final split = _split(lower, list, math.min(maxRank, 20000));
      if (split != null) {
        final parts = split.split(' ');
        final name = capitalized && !allCaps && !ocrNoise;
        final ok = !name ||
            (context != null && context.follows(_norm(parts[0]), _norm(parts[1])) > 0) ||
            (context == null && parts.every((p) => list.rank[p]! < 300));
        if (ok) best = split;
      }
      // Plus de deux mots collés (« jenesaispas » -> « je ne sais pas ») :
      // mots de 8 lettres ou plus, en mots courants (rang < 5 000 : un long
      // mot abîmé, « malheureusment », ne devient pas « malheur eus ment ») ;
      // un mot à majuscule seulement en mots très courants (rang < 1 000).
      if (best == null && lower.length >= 8 && _multiSplitLangs.contains(lang)) {
        final name = capitalized && !allCaps && !ocrNoise;
        final words = segment(lower, list,
            maxRank: name ? 1000 : math.min(maxRank, 5000),
            singles: singleLetterWords[lang] ?? const {},
            maxWords: 6);
        if (words != null && words.length >= 3) best = words.join(' ');
      }
    }
    final found = best;
    if (found == null || found == lower) return word;
    if (allCaps) return found.toUpperCase();
    if (capitalized) return found[0].toUpperCase() + found.substring(1);
    return found;
  }

  /// Nombres écrits avec des lettres : « 1er », « 2e », « 3ème », « 10h30 »,
  /// « 4K », « 5km », « 20ans ».
  static final RegExp _numberLike = RegExp(
      r'^\d+(?:er|re|e|è|ème|eme|nd|nde|nds|ndes|st|rd|th|h|h\d+|min|mn|s|km|kg|cm|mm|m|g|l|ml|cl|k|x|p|d|ans?)$',
      caseSensitive: false);

  /// Lettres que les chiffres et « | » imitent.
  static const Map<String, List<String>> _noiseLetters = {
    '0': ['o'], '1': ['l', 'i'], '|': ['l', 'i'], '5': ['s'], '8': ['b'],
    '3': ['e'], '4': ['a'], '6': ['b', 'g'], '7': ['t'], '9': ['g'], '2': ['z'],
  };

  /// [word] avec ses chiffres et « | » (et un « I » au milieu des minuscules)
  /// remplacés par les lettres qu'ils imitent : 16 variantes au plus.
  static List<String> _denoised(String word) {
    var variants = <String>[''];
    var noisy = 0;
    for (var i = 0; i < word.length; i++) {
      final c = word[i];
      var options = _noiseLetters[c];
      if (options == null && c == 'I' && i > 0 && word[i - 1] != word[i - 1].toUpperCase()) options = const ['l'];
      if (options != null && noisy < 4) {
        noisy++;
        variants = [for (final v in variants) for (final o in options) v + o];
      } else {
        variants = [for (final v in variants) v + c.toLowerCase()];
      }
    }
    return variants;
  }

  /// Meilleure coupure de [lower] en deux mots du dictionnaire, ou null.
  static String? _split(String lower, WordList list, int maxRank) {
    String? resolve(String part) {
      if (list.rank.containsKey(part)) return part;
      return list.byNorm[_strip(part)];
    }

    String? best;
    var bestScore = maxRank;
    for (var i = 2; i <= lower.length - 2; i++) {
      final a = resolve(lower.substring(0, i));
      final b = resolve(lower.substring(i));
      if (a == null || b == null) continue;
      final score = math.max(list.rank[a]!, list.rank[b]!);
      if (score < bestScore) {
        bestScore = score;
        best = '$a $b';
      }
    }
    return best;
  }
}
