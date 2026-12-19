/// Prépare une réplique pour la synthèse vocale, pour une lecture plus
/// naturelle (demande du 25/11/2026 : « voix de l'application plus naturelle »).
///
/// Le texte affiché dans l'historique n'est pas modifié : seul ce qui est dit
/// change.
///
/// - Sous-titre entièrement en MAJUSCULES (fréquent à la télé et dans les
///   sous-titres pour sourds et malentendants) : remis en minuscules avec une
///   majuscule en début de phrase. Sinon, les moteurs de voix épellent
///   certains mots (« NON » → « N, O, N ») et lisent d'un ton haché. Les sigles
///   courants (OK, TV, USA, FBI…) restent en majuscules.
/// - Nom du personnage en tête (« JEAN : Tu viens ? ») : retiré.
/// - Points de suspension : retirés en début de réplique (« ...et puis »),
///   transformés en courte pause entre deux mots (« Je...je » → « Je… je »).
/// - « !!! », « ?? » réduits à un seul signe ; guillemets retirés ; tiret
///   d'incise (« oui - enfin, non ») transformé en virgule ; tiret de fin
///   (« Je pense que – ») transformé en suspension ; signe sans mot devant
///   (« , et puis ») retiré. La ponctuation mal lue par l'OCR est réparée
///   avant, par `fixPunctuation` (`lib/punctuation.dart`).
/// - Ce que la voix épelait encore (19/12/2026, « certains mots sont mal lus
///   ou épelés ») : chiffre au milieu d'un mot (« s0n », « l1re » → « son »,
///   « lire ») ; petit mot sans voyelle qui n'est ni une abréviation ni une
///   onomatopée (« rn », « lnt » : bruit de lecture) retiré ; même consonne
///   répétée (« Pfffff », « Grrrr » → « Pff », « Grr »).
String speakableText(String text, {String lang = ''}) {
  final original = text.replaceAll(_spaces, ' ').trim();
  if (original.isEmpty) return original;
  var t = original;

  t = _removeSpeakerLabel(t);
  t = t.replaceAllMapped(_wordWithDigits, (m) => _undigit(m[0]!, lang));
  t = t.replaceAllMapped(_consonantRun, (m) => m[1]! + m[1]!);
  if (_vowelLangs.contains(lang)) t = _dropNoiseWords(t);
  // Lettres espacées (« N O N ») : un seul mot, sinon chaque lettre est dite.
  t = t.replaceAllMapped(_spacedLetters, (m) => m[0]!.replaceAll(' ', ''));
  if (isAllCaps(t)) {
    t = sentenceCase(t, lang: lang);
  } else {
    // Mot en majuscules dans un sous-titre en minuscules (« Il a dit NON ! »),
    // réplique courte (« NON. ») ou majuscule mal lue au milieu d'un mot
    // (« vIens ») : les moteurs de voix l'épelaient lettre par lettre
    // (retour du 26/11/2026). Sigles, chiffres romains et mots avec chiffres
    // gardés.
    t = t.replaceAllMapped(_word, (m) => _calmWord(m[0]!, lang));
  }

  t = t
      .replaceAll(_quotes, '')
      .replaceAll(_leadingEllipsis, '')
      .replaceAll(_leadingMarks, '')
      .replaceAll(_trailingDash, '…')
      .replaceAll(_dots, '…')
      .replaceAllMapped(_glued, (m) => '${m[1]}… ')
      .replaceAllMapped(_repeatedMarks, (m) => m[1]!)
      .replaceAll(_incise, ', ')
      .replaceAll(_spaceBeforeComma, '')
      .replaceAll(_spaces, ' ')
      .trim();
  // Il ne reste que de la ponctuation : on garde le texte d'origine.
  return _letterOrDigit.hasMatch(t) ? t : original;
}

/// Vrai si le texte est écrit en majuscules (au moins 4 lettres, aucune minuscule).
bool isAllCaps(String text) {
  var upper = 0;
  for (final m in _cased.allMatches(text)) {
    if (_lower.hasMatch(m[0]!)) return false;
    upper++;
  }
  return upper >= 4;
}

/// « TU VIENS ? NON. » → « Tu viens ? Non. » ; sigles connus gardés.
/// Anglais : « I » et « I'm » gardent leur majuscule. Turc : « I » → « ı ».
String sentenceCase(String text, {String lang = ''}) {
  final lowered = text.replaceAllMapped(_word, (m) {
    final w = m[0]!;
    if (_acronyms.contains(w)) return w;
    if (lang == 'en' && w == 'I') return w;
    // Turc : I sans point → ı, İ → i (toLowerCase ne le fait pas).
    if (lang == 'tr') return w.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase();
    return w.toLowerCase();
  });
  // Majuscule au début et après une fin de phrase.
  return lowered.replaceAllMapped(
    _sentenceStart,
    (m) => '${m[1]}${m[2]!.toUpperCase()}',
  );
}

/// « NON » -> « Non », « vIens » -> « viens », « PARIS » -> « Paris » ;
/// « FBI », « XIV », « MI6 » inchangés.
String _calmWord(String w, String lang) {
  if (w.length < 2 || !_upperInside.hasMatch(w.substring(1))) return w;
  if (_acronyms.contains(w) || _roman.hasMatch(w) || _digit.hasMatch(w)) return w;
  final rest = w.substring(1);
  final lowered = lang == 'tr'
      ? rest.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase()
      : rest.toLowerCase();
  return w.substring(0, 1) + lowered;
}

/// « s0n » → « son », « l1re » → « lire », « C0mment » → « Comment » ;
/// français : « 1l », « 1ls » → « Il », « Ils ». Gardés : « 1er », « 2e »,
/// « 10h30 », « x2 », « mp3 », « 4x4 », « MI6 », « R2D2 » (chiffre au bord du
/// mot, ou pas de minuscule).
String _undigit(String w, String lang) {
  if (!_digit.hasMatch(w)) return w;
  if (lang == 'fr') {
    final il = _frenchIl.firstMatch(w);
    if (il != null) return 'Il${il[1]}';
  }
  if (!_lower.hasMatch(w)) return w;
  final out = StringBuffer();
  for (var i = 0; i < w.length; i++) {
    final c = w[i];
    if (!_digit.hasMatch(c)) {
      out.write(c);
      continue;
    }
    // Chiffre au bord du mot ou à côté d'un autre chiffre : un vrai nombre.
    if (i == 0 || i == w.length - 1) return w;
    final prev = w[i - 1], next = w[i + 1];
    if (!_letter.hasMatch(prev) || !_letter.hasMatch(next)) return w;
    final letter = c == '1'
        ? (_vowel.hasMatch(prev) || _vowel.hasMatch(next) ? 'l' : 'i')
        : _digitLetters[c];
    if (letter == null) return w;
    out.write(_upperInside.hasMatch(prev) && _upperInside.hasMatch(next) ? letter.toUpperCase() : letter);
  }
  return out.toString();
}

/// Petits mots sans voyelle que les moteurs épellent : « rn », « lnt », « tll »
/// (morceaux mal lus). Abréviations et onomatopées gardées (« Mme », « Hmm »).
/// Seulement s'il reste d'autres mots.
String _dropNoiseWords(String t) {
  final words = _word.allMatches(t).toList();
  if (words.length < 2) return t;
  var real = 0;
  for (final m in words) {
    if (_vowel.hasMatch(m[0]!)) real++;
  }
  if (real == 0) return t;
  return t.replaceAllMapped(_noiseWord, (m) {
    final w = m[1]!;
    if (_vowel.hasMatch(w) || _keepNoVowel.contains(w.toLowerCase())) return m[0]!;
    // « TV », « HP », « SMS » : sigles en majuscules, lus lettre par lettre exprès.
    if (w.length > 1 && w == w.toUpperCase()) return m[0]!;
    return '';
  });
}

String _removeSpeakerLabel(String t) {
  final m = _speakerLabel.firstMatch(t);
  if (m == null) return t;
  final rest = t.substring(m.end).trim();
  // Il faut une vraie réplique après le nom, et un nom court (1 ou 2 mots).
  if (!_letter.hasMatch(rest)) return t;
  final name = m[1]!.trim();
  // Au moins 3 lettres, pas un sigle ni un mot d'avertissement (« ATTENTION : »).
  if (_letter.allMatches(name).length < 3) return t;
  if (_acronyms.contains(name) || _notNames.contains(name)) return t;
  // Sous-titre tout en majuscules : « ATTENTION : DANGER » n'est pas un nom.
  if (isAllCaps(rest)) return t;
  return rest;
}

/// Sigles laissés en majuscules quand un sous-titre en majuscules est remis
/// en minuscules (sinon « Fbi » serait lu comme un mot).
/// Pas de sigle qui est aussi un mot courant d'une des langues lues
/// (« UN » en français, « US » en anglais, « EU » en portugais, « VI » en italien…).
const Set<String> _acronyms = {
  'OK', 'TV', 'USA', 'UK', 'UE', 'FBI', 'CIA', 'NSA', 'KGB', 'ONU', 'SOS', 'ADN',
  'DNA', 'GPS', 'PC', 'SMS', 'BBC', 'CNN', 'NYPD', 'LAPD', 'SNCF', 'RER', 'PDG',
  'CEO', 'QG', 'HQ', 'VIP', 'SUV', 'NASA', 'BMW', 'DJ', 'RAF', 'URSS', 'USSR',
  'BND', 'DDR', 'BRD', 'RAI', 'MI6', 'NHS', 'NYC',
};

/// Mots en majuscules suivis de « : » qui ne sont pas des noms de personnage.
const Set<String> _notNames = {
  'ATTENTION', 'NOTE', 'ALERTE', 'AVERTISSEMENT', 'WARNING', 'ACHTUNG', 'HINWEIS',
  'ATENCIÓN', 'AVISO', 'ATTENZIONE', 'AVVISO', 'ATENÇÃO', 'NON', 'OUI', 'YES', 'NEIN',
  'JA', 'NO', 'SÍ', 'NÃO', 'SIM', 'PS', 'INFO', 'FLASH', 'BREAKING',
};

/// Langues où un mot sans voyelle est presque toujours une erreur de lecture
/// (pas le tchèque, le croate, le polonais : « vlk », « prst », « w »).
const Set<String> _vowelLangs = {'fr', 'en', 'es', 'it', 'pt'};

/// Sans voyelle, mais à dire : abréviations, unités, onomatopées.
const Set<String> _keepNoVowel = {
  'mr', 'mrs', 'ms', 'dr', 'st', 'mme', 'mlle', 'mm', 'km', 'kg', 'cm', 'ml', 'cl',
  'hmm', 'hm', 'mmh', 'mh', 'mmm', 'pff', 'pfft', 'psst', 'pst', 'chh', 'shh', 'sh',
  'brr', 'grr', 'tss', 'tsk', 'zz', 'bzz', 'nth', 'vs', 'jr', 'sr', 'pc', 'tv', 'hp', 'xp',
  'mhm', 'hmph', 'tch', 'tst', 'pfff', 'cf',
};

const Map<String, String> _digitLetters = {
  '0': 'o', '5': 's', '8': 'b', '3': 'e', '4': 'a', '6': 'b', '7': 't', '9': 'g', '2': 'z',
};

final RegExp _spaces = RegExp(r'\s+');
final RegExp _vowel = RegExp(r'[aeiouyàâäáãåéèêëíìîïóòôöõúùûüýÿœæAEIOUYÀÂÄÁÃÅÉÈÊËÍÌÎÏÓÒÔÖÕÚÙÛÜÝŸŒÆ]');
final RegExp _wordWithDigits = RegExp(r'(?<![\p{L}\p{N}])[\p{L}\p{N}]*\p{N}[\p{L}\p{N}]*', unicode: true);
final RegExp _frenchIl = RegExp(r'^1[lI](s?)$');
/// Même consonne minuscule trois fois ou plus (« Pfffff », « Grrrr »,
/// « Hmmmm ») ; pas « XXX » (30) ni « www ».
final RegExp _consonantRun = RegExp(r'([b-df-hj-np-tvxz])\1{2,}');
/// Mot de 2 à 4 lettres, seul (pas une partie de « l'homme » ou « peut-être »).
final RegExp _noiseWord =
    RegExp(r"(?<![\p{L}\p{N}'’\-])(\p{L}{2,4})(?![\p{L}\p{N}'’\-])\s?", unicode: true);
final RegExp _letter = RegExp(r'\p{L}', unicode: true);
final RegExp _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);
final RegExp _cased = RegExp(r'[\p{Lu}\p{Ll}]', unicode: true);
final RegExp _lower = RegExp(r'\p{Ll}', unicode: true);
final RegExp _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);
final RegExp _upperInside = RegExp(r'\p{Lu}', unicode: true);
final RegExp _digit = RegExp(r'\p{N}', unicode: true);
/// Chiffres romains (« Louis XIV », « Rocky II »), lus comme des nombres.
final RegExp _roman = RegExp(r'^(?=[IVX]{2,})X{0,3}(?:IX|IV|V?I{0,3})$');
/// Au moins trois lettres majuscules séparées par une espace (« N O N »).
final RegExp _spacedLetters =
    RegExp(r'(?<![\p{L}\p{N}])\p{Lu}(?: \p{Lu}){2,}(?![\p{L}\p{N}])', unicode: true);

/// « JEAN : », « MME DUPONT: », « JEAN-PIERRE : » en tête de réplique.
final RegExp _speakerLabel =
    RegExp(r"^(\p{Lu}[\p{Lu}'’\-]*(?: \p{Lu}[\p{Lu}'’\-.]*)?)\s?:\s+", unicode: true);

final RegExp _quotes = RegExp(r'["“”«»„‟‹›]');
final RegExp _leadingEllipsis = RegExp(r'^(?:\.{2,}|…)\s*');
/// « , et puis » (fin d'un sous-titre qui s'allonge) : signe sans mot devant.
final RegExp _leadingMarks = RegExp(r'^[,;:.!?]+\s*');
/// « Je pense que – » : phrase qui continue au sous-titre suivant → suspension.
final RegExp _trailingDash = RegExp(r'(?<=\p{L})\s*[-–—]+$', unicode: true);
final RegExp _dots = RegExp(r'\.{2,}|…+');
final RegExp _glued = RegExp(r'(\p{L})…(?=\p{L})', unicode: true);
final RegExp _repeatedMarks = RegExp(r'([!?])\1+');
final RegExp _incise = RegExp(r'(?<=\p{L})\s+[-–—]\s+(?=\p{L})', unicode: true);
/// « demain . » (après un guillemet retiré) → « demain. » ; « ? » et « ! » gardent leur espace.
final RegExp _spaceBeforeComma = RegExp(r'\s+(?=[.,…])');

/// Début de texte, ou fin de phrase suivie d'espaces, puis la 1re lettre.
final RegExp _sentenceStart = RegExp(r'(^[^\p{L}]*|[.!?…]\s+[^\p{L}]*)(\p{Ll})', unicode: true);
