import 'spell_fixer.dart' show WordList;

/// Apostrophes perdues par la reconnaissance de texte (19/12/2026 : « certains
/// mots sont mal lus ou épelés »).
///
/// L'apostrophe est le plus petit signe d'un sous-titre : la caméra la perd
/// souvent. « j'ai » devient « j ai » (la voix disait « ji, ai ») ou « jai »,
/// « c'est » devient « c est » ou « cest », « don't » devient « don t » ou
/// « dont ». On la remet avant la correction des mots et la voix.
///
/// Français, italien, catalan : lettre d'élision seule devant un mot qui
/// commence par une voyelle ou un h (« j ai » → « j'ai », « l amico » →
/// « l'amico ») ; français, avec le dictionnaire : élision collée (« jai »,
/// « cest », « lhomme », « daccord » → « j'ai », « c'est », « l'homme »,
/// « d'accord »), et « a t il » → « a-t-il ». Anglais : « I m », « don t »,
/// « it s » et les formes collées sûres (« dont », « cant », « Im », « youre »).
String restoreApostrophes(String text, {String lang = '', WordList? dict}) {
  if (text.isEmpty) return text;
  var t = text;
  if (_elisionLetters.containsKey(lang)) {
    final letters = _elisionLetters[lang]!;
    t = t.replaceAllMapped(_isolatedElision, (m) {
      final letter = m[1]!, rest = m[2]!;
      if (!letters.contains(letter.toLowerCase())) return m[0]!;
      // « M Dupont », « S Holmes » : initiale ou abréviation devant un nom.
      if (_isUpper(rest[0]) && !_beforeName.contains(letter.toLowerCase())) return m[0]!;
      if (dict != null) {
        // « s ais », « l umineux » : un mot coupé après sa 1re lettre, pas une
        // élision (« sais », « lumineux ») : mot entier courant, ou morceau qui
        // n'est pas un mot. Même prononciation pour « l a » / « la ».
        final joined = (letter + rest).toLowerCase();
        final r = dict.rank[joined];
        final restKnown = dict.rank.containsKey(rest.toLowerCase());
        if (r != null && !dict.learned.contains(joined) && (r < _commonRank || !restKnown)) return letter;
      }
      return "$letter'";
    });
    if (lang == 'fr') {
      t = t.replaceAllMapped(_frenchTil, (m) => '${m[1]}-t-');
      if (dict != null) t = _gluedFrench(t, dict);
    }
  } else if (lang == 'en') {
    t = t.replaceAllMapped(_englishSuffix, (m) {
      final word = m[1]!, suffix = m[2]!;
      final ok = switch (suffix) {
        'm' => word == 'I',
        't' => _englishNt.contains(word.toLowerCase()),
        's' => true,
        're' => _englishRe.contains(word.toLowerCase()),
        've' => _englishVe.contains(word.toLowerCase()),
        'll' => _englishLl.contains(word.toLowerCase()),
        'd' => _englishD.contains(word.toLowerCase()),
        _ => false,
      };
      return ok ? "$word'$suffix" : m[0]!;
    });
    t = t.replaceAllMapped(_word, (m) {
      final w = m[0]!;
      final fixed = _englishGlued[w.toLowerCase()];
      if (fixed == null) return w;
      // « Dont » en début de phrase, « DONT » en majuscules.
      if (w == w.toUpperCase() && w.length > 1) return fixed.toUpperCase();
      if (_isUpper(w[0])) return fixed[0].toUpperCase() + fixed.substring(1);
      return fixed;
    });
  }
  return t;
}

/// Rang sous lequel un mot est assez courant pour ne pas être une élision mal
/// lue (« jai », « cest », « nest » sont dans le dictionnaire, tirés de
/// sous-titres mal écrits, mais rares : rang 8 500, 10 000, 32 700).
const int _commonRank = 5000;

/// « jai » → « j'ai » : mot rare (ou inconnu) fait d'une lettre d'élision et
/// d'un mot bien plus courant (20 fois au moins). Un nom au milieu d'une
/// phrase (« Lamar ») n'est pas touché.
String _gluedFrench(String text, WordList dict) {
  return text.replaceAllMapped(_word, (m) {
    final w = m[0]!;
    final g = _gluedElision.firstMatch(w);
    if (g == null) return w;
    // Mot qui fait partie d'une élision ou d'un trait d'union (« aujourd'hui »).
    if (m.start > 0 && "'’-".contains(text[m.start - 1])) return w;
    if (m.end < text.length && "'’".contains(text[m.end])) return w;
    if (_isUpper(w[0]) && w != w.toUpperCase() && !_atSentenceStart(text, m.start)) return w;
    final lower = w.toLowerCase();
    final prefix = g[1]!, rest = g[2]!;
    final restLower = rest.toLowerCase();
    if (restLower.length < 2 && restLower != 'y' && restLower != 'a') return w;
    // « ca » (pour « ça »), « da », « ja » : pas des élisions.
    if (restLower == 'a' && !'lmtn'.contains(prefix.toLowerCase())) return w;
    final rr = dict.rank[restLower];
    if (rr == null || rr >= 20000) return w;
    final rt = dict.rank[lower];
    if (rt != null && (dict.learned.contains(lower) || rt < _commonRank || rr * 20 >= rt)) return w;
    return "$prefix'$rest";
  });
}

bool _isUpper(String c) => c != c.toLowerCase();

bool _atSentenceStart(String text, int index) {
  final before = text.substring(0, index).trimRight();
  return before.isEmpty || RegExp(r'[.!?…:¦-]$').hasMatch(before);
}

/// Lettres et mots d'élision par langue (en minuscules).
const Map<String, Set<String>> _elisionLetters = {
  'fr': {'c', 'd', 'j', 'l', 'm', 'n', 's', 't', 'qu', 'jusqu', 'lorsqu', 'puisqu', 'quoiqu'},
  // Pas « un » : « un amico » s'écrit sans apostrophe.
  'it': {'l', 'c', 'd', 'm', 't', 's', 'v', 'n', 'dell', 'dall', 'nell', 'sull', 'all', 'quell', 'quest'},
  'ca': {'l', 'd', 'm', 't', 's', 'n'},
};

/// Élisions possibles devant un nom (« L'Amérique », « D'Artagnan », « qu'Arnauld »).
const Set<String> _beforeName = {'l', 'd', 'qu', 'jusqu', 'lorsqu', 'puisqu', 'dell', 'dall', 'nell', 'all', 'sull'};

const String _vowels = 'aeiouyhàâäéèêëîïôöùûüœæAEIOUYHÀÂÄÉÈÊËÎÏÔÖÙÛÜŒÆ';

/// Lettre d'élision seule et son espace, devant un mot qui commence par une
/// voyelle (mot suivant capturé sans être pris : « l'ami » reste à corriger).
final RegExp _isolatedElision = RegExp(
  "(?<![\\p{L}\\p{N}'’.])(\\p{L}{1,6})\\s(?=([$_vowels]\\p{L}*))",
  unicode: true,
);

/// « a t il », « va t on », « a t'elle » → « a-t-il ».
final RegExp _frenchTil = RegExp(r"(\p{L})\s+-?t['’-]?\s*(?=(il|elle|on)(?![\p{L}]))", unicode: true);

/// Mot qui commence par une lettre d'élision française suivie d'une voyelle.
final RegExp _gluedElision = RegExp(
  "^(qu|Qu|QU|[cdjlmnstCDJLMNST])([$_vowels]\\p{L}*)\$",
  unicode: true,
);

final RegExp _word = RegExp(r'\p{L}+', unicode: true);

/// « I m », « don t », « it s », « you re », « I ve », « we ll », « he d ».
/// Pas le début d'un mot mal lu (« It d0esn't » : « d » suivi d'un chiffre).
final RegExp _englishSuffix =
    RegExp(r"(?<![\p{L}\p{N}'’|])(\p{L}+)\s(m|t|s|re|ve|ll|d)(?![\p{L}\p{N}'’|])", unicode: true);

const Set<String> _englishNt = {
  'don', 'can', 'won', 'isn', 'aren', 'didn', 'doesn', 'wasn', 'weren', 'couldn',
  'wouldn', 'shouldn', 'haven', 'hasn', 'hadn', 'ain', 'mustn', 'needn',
};
const Set<String> _englishRe = {'you', 'we', 'they', 'who', 'what', 'there', 'where'};
const Set<String> _englishVe = {'i', 'you', 'we', 'they', 'who', 'could', 'would', 'should', 'might', 'must'};
const Set<String> _englishLl = {'i', 'you', 'he', 'she', 'it', 'we', 'they', 'that', 'there', 'who', 'what', 'this'};
const Set<String> _englishD = {'i', 'you', 'he', 'she', 'we', 'they', 'it', 'that', 'who', 'there'};

/// Formes collées sans autre sens courant dans un sous-titre.
const Map<String, String> _englishGlued = {
  'dont': "don't", 'cant': "can't", 'wont': "won't", 'didnt': "didn't", 'doesnt': "doesn't",
  'isnt': "isn't", 'arent': "aren't", 'wasnt': "wasn't", 'werent': "weren't",
  'couldnt': "couldn't", 'wouldnt': "wouldn't", 'shouldnt': "shouldn't", 'havent': "haven't",
  'hasnt': "hasn't", 'hadnt': "hadn't", 'aint': "ain't", 'mustnt': "mustn't", 'neednt': "needn't",
  'youre': "you're", 'theyre': "they're", 'thats': "that's", 'whats': "what's",
  'theres': "there's", 'wheres': "where's", 'whos': "who's", 'ive': "I've", 'youve': "you've",
  'weve': "we've", 'theyve': "they've", 'youll': "you'll", 'theyll': "they'll",
  'shes': "she's", 'hes': "he's", 'im': "I'm", 'youd': "you'd", 'theyd': "they'd",
};
