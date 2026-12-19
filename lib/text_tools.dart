import 'dart:math' as math;

import 'languages.dart' show isCjkRune;

final RegExp _soundTags = RegExp(r'\[[^\]]*\]|\([^)]*\)');
final RegExp _junkChars = RegExp(r'[♪♫#*|¦_~<>{}\\]');
// Tiret de dialogue, y compris mal lu par l'OCR (« ~ », « _ », « • », « · ») :
// le petit tiret du début de ligne est souvent mal vu (retour du 02/12/2026,
// « une seule voix quand deux personnes se parlent »).
final RegExp _dialogueDash = RegExp(r'^[-–—－‐‑‒―_~•·]+\s*');
// Tiret lu comme un point ou une virgule : « . Non. » (jamais du vrai texte).
final RegExp _dotDash = RegExp(r'^[.,]\s+(?=[\p{Lu}¿¡])', unicode: true);
final RegExp _inlineDialogue =
    RegExp(r'(?<=[.!?…])\s+[-–—](?:\s+|(?=[\p{Lu}¿¡]))', unicode: true);
final RegExp _letter = RegExp(r'\p{L}', unicode: true);
final RegExp _endsWithPunct = RegExp(r'[.!?…:;,。！？、，：；]$');
final RegExp _spaces = RegExp(r'\s+');
final RegExp _pipeIl = RegExp(r'(?<!\p{L})\|(?=[lL][sS]?(?!\p{L}))', unicode: true);
final RegExp _pipeEnglishI = RegExp(r"\|(?=['’](?:m|ll|ve|d)(?!\p{L}))", unicode: true);
final RegExp _pipeInWord = RegExp(r"\|(?=['’]?\p{L})|(?<=\p{L})\|", unicode: true);

/// « | » collé à des lettres : un « I » ou un « l » mal lu par l'OCR, qui
/// coupait le mot en deux une fois le « | » retiré. « |l » -> « Il »,
/// « a|ors » -> « alors », « |'homme » -> « l'homme », « |'m » -> « I'm ».
/// Un « | » isolé reste un symbole parasite.
String fixPipes(String line) {
  if (!line.contains('|')) return line;
  return line
      .replaceAll(_pipeIl, 'I')
      .replaceAll(_pipeEnglishI, 'I')
      .replaceAll(_pipeInWord, 'l');
}

/// Ligatures que la reconnaissance de texte renvoie parfois (« ﬁ » dans
/// « ﬁni ») : la voix les épelait ou les sautait.
const Map<String, String> _ligatures = {
  'ﬀ': 'ff', 'ﬁ': 'fi', 'ﬂ': 'fl', 'ﬃ': 'ffi', 'ﬄ': 'ffl', 'ﬅ': 'st', 'ﬆ': 'st', 'Ĳ': 'IJ', 'ĳ': 'ij',
};

/// Lettres cyrilliques et grecques qui ressemblent à des lettres latines
/// (« Сomment » avec un С cyrillique) : remplacées dans un mot qui a aussi des
/// lettres latines, sinon la voix française ne sait pas le lire.
const Map<String, String> _lookalikes = {
  'А': 'A', 'В': 'B', 'Е': 'E', 'К': 'K', 'М': 'M', 'Н': 'H', 'О': 'O', 'Р': 'P', 'С': 'C',
  'Т': 'T', 'Х': 'X', 'а': 'a', 'е': 'e', 'о': 'o', 'р': 'p', 'с': 'c', 'у': 'y', 'х': 'x',
  'і': 'i', 'ј': 'j', 'ѕ': 's', 'Α': 'A', 'Β': 'B', 'Ε': 'E', 'Ζ': 'Z', 'Η': 'H', 'Ι': 'I',
  'Κ': 'K', 'Μ': 'M', 'Ν': 'N', 'Ο': 'O', 'Ρ': 'P', 'Τ': 'T', 'Υ': 'Y', 'Χ': 'X', 'ο': 'o',
};
/// Lettres vietnamiennes (et ư, ơ, ė, ĩ, ũ, ǎ…) qu'aucune des langues lues
/// n'emploie, renvoyées par la reconnaissance de texte à la place des lettres
/// accentuées françaises (export de mots appris du 19/12/2026 : « prết »,
/// « arrếte », « enchantề », « cộté », « qưelle », « télėphone », « dėjà ») :
/// ramenées à la lettre la plus proche (circonflexe gardé, « ė » → « é ») ; le
/// dictionnaire remet ensuite le bon accent (« enchantê » → « enchanté »).
const Map<String, String> _foreignAccents = {
  'Ạ': 'A', 'ạ': 'a', 'Ả': 'A', 'ả': 'a', 'Ấ': 'Â', 'ấ': 'â', 'Ầ': 'Â', 'ầ': 'â', 'Ẩ': 'Â', 'ẩ': 'â', 'Ẫ': 'Â', 'ẫ': 'â', 'Ậ': 'Â', 'ậ': 'â', 'Ắ': 'A', 'ắ': 'a', 'Ằ': 'A', 'ằ': 'a', 'Ẳ': 'A', 'ẳ': 'a', 'Ẵ': 'A', 'ẵ': 'a', 'Ặ': 'A', 'ặ': 'a', 'Ẹ': 'E', 'ẹ': 'e', 'Ẻ': 'E', 'ẻ': 'e', 'Ẽ': 'E', 'ẽ': 'e', 'Ế': 'Ê', 'ế': 'ê', 'Ề': 'Ê', 'ề': 'ê', 'Ể': 'Ê', 'ể': 'ê', 'Ễ': 'Ê', 'ễ': 'ê', 'Ệ': 'Ê', 'ệ': 'ê', 'Ỉ': 'I', 'ỉ': 'i', 'Ị': 'I', 'ị': 'i', 'Ọ': 'O', 'ọ': 'o', 'Ỏ': 'O', 'ỏ': 'o', 'Ố': 'Ô', 'ố': 'ô', 'Ồ': 'Ô', 'ồ': 'ô', 'Ổ': 'Ô', 'ổ': 'ô', 'Ỗ': 'Ô', 'ỗ': 'ô', 'Ộ': 'Ô', 'ộ': 'ô', 'Ớ': 'O', 'ớ': 'o', 'Ờ': 'O', 'ờ': 'o', 'Ở': 'O', 'ở': 'o', 'Ỡ': 'O', 'ỡ': 'o', 'Ợ': 'O', 'ợ': 'o', 'Ụ': 'U', 'ụ': 'u', 'Ủ': 'U', 'ủ': 'u', 'Ứ': 'U', 'ứ': 'u', 'Ừ': 'U', 'ừ': 'u', 'Ử': 'U', 'ử': 'u', 'Ữ': 'U', 'ữ': 'u', 'Ự': 'U', 'ự': 'u', 'Ỳ': 'Y', 'ỳ': 'y', 'Ỵ': 'Y', 'ỵ': 'y', 'Ỷ': 'Y', 'ỷ': 'y', 'Ỹ': 'Y', 'ỹ': 'y', 'Ư': 'U', 'ư': 'u', 'Ơ': 'O', 'ơ': 'o', 'Ĩ': 'I', 'ĩ': 'i', 'Ũ': 'U', 'ũ': 'u', 'Ǎ': 'A', 'ǎ': 'a', 'Ǐ': 'I', 'ǐ': 'i', 'Ǒ': 'O', 'ǒ': 'o', 'Ǔ': 'U', 'ǔ': 'u', 'ė': 'é', 'Ė': 'É',
};

final RegExp _ligatureRe = RegExp('[${_ligatures.keys.join()}]');
final RegExp _foreignAccentRe = RegExp('[${_foreignAccents.keys.join()}]');
final RegExp _mixedScriptWord = RegExp(r'[\p{L}]+', unicode: true);
final RegExp _latinLetter = RegExp(r'[A-Za-zÀ-ɏ]');
final RegExp _lookalikeRe = RegExp('[${_lookalikes.keys.join()}]');

/// Caractères « déguisés » rendus lisibles pour la voix et le dictionnaire
/// (19/12/2026, « certains mots sont mal lus ou épelés ») : lettres et
/// chiffres pleine largeur (« ｏｕｉ », renvoyés par les moteurs chinois et
/// japonais) → latin ordinaire ; ligatures (« ﬁ ») ; lettres cyrilliques ou
/// grecques glissées dans un mot latin. La ponctuation pleine largeur
/// (« ， », « ？ », « － ») est gardée.
String foldLookalikes(String line) {
  var t = line;
  if (t.runes.any((r) => (r >= 0xFF10 && r <= 0xFF19) || (r >= 0xFF21 && r <= 0xFF3A) || (r >= 0xFF41 && r <= 0xFF5A))) {
    t = String.fromCharCodes(t.runes.map((r) =>
        (r >= 0xFF10 && r <= 0xFF19) || (r >= 0xFF21 && r <= 0xFF3A) || (r >= 0xFF41 && r <= 0xFF5A) ? r - 0xFEE0 : r));
  }
  if (_ligatureRe.hasMatch(t)) t = t.replaceAllMapped(_ligatureRe, (m) => _ligatures[m[0]]!);
  if (_foreignAccentRe.hasMatch(t)) t = t.replaceAllMapped(_foreignAccentRe, (m) => _foreignAccents[m[0]]!);
  if (_lookalikeRe.hasMatch(t)) {
    t = t.replaceAllMapped(_mixedScriptWord, (m) {
      final w = m[0]!;
      if (!_lookalikeRe.hasMatch(w) || !_latinLetter.hasMatch(w)) return w;
      return w.replaceAllMapped(_lookalikeRe, (c) => _lookalikes[c[0]]!);
    });
  }
  return t;
}

/// La ligne commence par un tiret de dialogue (aussi « ~ », « _ », « • »,
/// ou « . » suivi d'une majuscule, tirets mal lus).
bool startsWithDash(String line) {
  final t = line.trimLeft();
  return _dialogueDash.hasMatch(t) || _dotDash.hasMatch(t);
}

/// Transforme les lignes lues par l'OCR en une phrase prête à être dite.
///
/// - retire les descriptions sonores [Musique] (rires) si demandé,
/// - retire les symboles parasites (♪, |, #…),
/// - écarte les lignes qui ne ressemblent pas à du texte (bruit de l'OCR),
/// - sépare les répliques de dialogue (« - Oui. » / « - Non. ») par une pause.
String cleanSubtitle(List<String> lines, {bool removeSoundTags = true}) =>
    subtitleParts(lines, removeSoundTags: removeSoundTags).join(' ');

/// Comme [cleanSubtitle], mais renvoie chaque réplique séparément :
/// « - Tu viens ? » / « - Non » donne ['Tu viens ?', 'Non.'].
List<String> subtitleParts(List<String> lines, {bool removeSoundTags = true}) {
  final parts = <String>[];
  var buffer = '';

  // « - Oui. - Non. » sur une seule ligne : on sépare les répliques.
  final expanded = <String>[];
  for (final raw in lines) {
    final pieces = raw.split(_inlineDialogue);
    for (var i = 0; i < pieces.length; i++) {
      expanded.add(i == 0 ? pieces[i] : '- ${pieces[i]}');
    }
  }

  for (final raw in expanded) {
    var line = raw.trim();
    if (removeSoundTags) line = line.replaceAll(_soundTags, ' ').trim();
    // Tiret repéré avant de retirer les symboles parasites (« ~ », « _ »).
    final dash = startsWithDash(line);
    if (dash) line = line.replaceFirst(_dialogueDash, '').replaceFirst(_dotDash, '');
    line = fixPipes(foldLookalikes(line)).replaceAll(_junkChars, ' ').replaceAll(_spaces, ' ').trim();
    if (line.isEmpty || !_looksLikeText(line)) continue;

    if (dash && buffer.isNotEmpty) {
      parts.add(buffer);
      buffer = '';
    }
    if (line.isEmpty) continue;
    // Chinois, japonais : deux lignes se suivent sans espace.
    final glue = buffer.isNotEmpty &&
            isCjkRune(buffer.runes.last) &&
            isCjkRune(line.runes.first)
        ? ''
        : ' ';
    buffer = buffer.isEmpty ? line : '$buffer$glue$line';
  }
  if (buffer.isNotEmpty) parts.add(buffer);

  // Pause entre les répliques d'un dialogue ; la dernière garde sa ponctuation
  // d'origine, pour savoir si la phrase continue dans le sous-titre suivant.
  if (parts.length > 1) {
    for (var i = 0; i < parts.length - 1; i++) {
      if (_endsWithPunct.hasMatch(parts[i])) continue;
      // Chinois, japonais : point « 。 » ; ailleurs « . ».
      final last = parts[i].runes.isEmpty ? 0 : parts[i].runes.last;
      parts[i] = '${parts[i]}${isCjkRune(last) ? '。' : '.'}';
    }
  }
  return [
    for (final p in parts)
      if (p.trim().isNotEmpty) p.replaceAll(_spaces, ' ').trim(),
  ];
}

bool _looksLikeText(String line) {
  final compact = line.replaceAll(' ', '');
  if (compact.isEmpty) return false;
  final letters = _letter.allMatches(compact).length;
  return letters >= 2 && letters / compact.length >= 0.6;
}

const Map<String, String> _accents = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a',
  'ç': 'c',
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e',
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i',
  'ñ': 'n',
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o',
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u',
  'ý': 'y', 'ÿ': 'y',
  'ß': 'ss', 'œ': 'oe', 'æ': 'ae',
  // Langues d'Europe centrale et du Nord, roumain, turc
  'ą': 'a', 'ă': 'a', 'ā': 'a',
  'ć': 'c', 'č': 'c',
  'ď': 'd', 'đ': 'd',
  'ę': 'e', 'ě': 'e', 'ē': 'e',
  'ğ': 'g',
  'ı': 'i', 'ī': 'i',
  'ł': 'l', 'ľ': 'l', 'ĺ': 'l',
  'ń': 'n', 'ň': 'n',
  'ő': 'o', 'ø': 'o',
  'ř': 'r', 'ŕ': 'r',
  'ś': 's', 'š': 's', 'ş': 's', 'ș': 's',
  'ť': 't', 'ţ': 't', 'ț': 't',
  'ů': 'u', 'ű': 'u', 'ū': 'u',
  'ź': 'z', 'ż': 'z', 'ž': 'z',
  // Lettres vietnamiennes et voisines, que la reconnaissance de texte renvoie
  // pour des lettres accentuées françaises (« prết », « cộté », « télėphone »).
  'ạ': 'a', 'ả': 'a', 'ấ': 'a', 'ầ': 'a', 'ẩ': 'a', 'ẫ': 'a', 'ậ': 'a', 'ắ': 'a', 'ằ': 'a', 'ẳ': 'a', 'ẵ': 'a', 'ặ': 'a', 'ẹ': 'e', 'ẻ': 'e', 'ẽ': 'e', 'ế': 'e', 'ề': 'e', 'ể': 'e', 'ễ': 'e', 'ệ': 'e', 'ỉ': 'i', 'ị': 'i', 'ọ': 'o', 'ỏ': 'o', 'ố': 'o', 'ồ': 'o', 'ổ': 'o', 'ỗ': 'o', 'ộ': 'o', 'ớ': 'o', 'ờ': 'o', 'ở': 'o', 'ỡ': 'o', 'ợ': 'o', 'ụ': 'u', 'ủ': 'u', 'ứ': 'u', 'ừ': 'u', 'ử': 'u', 'ữ': 'u', 'ự': 'u', 'ỳ': 'y', 'ỵ': 'y', 'ỷ': 'y', 'ỹ': 'y', 'ư': 'u', 'ơ': 'o', 'ĩ': 'i', 'ũ': 'u', 'ǎ': 'a', 'ǐ': 'i', 'ǒ': 'o', 'ǔ': 'u', 'ė': 'e', 'ō': 'o',
};

/// Tout sauf les lettres et chiffres (de toutes les écritures : latin,
/// chinois, japonais, coréen…).
final RegExp _nonAlnum = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

final RegExp _edgeEllipsis = RegExp(r'^(\.{2,}|…)\s*|\s*(\.{2,}|…)$');

/// Prépare un sous-titre pour la traduction : retire les points de suspension
/// de début et de fin (« ...et puis » / « je pense que... »), qui marquent
/// une phrase coupée entre deux sous-titres et gênent la traduction.
String prepareForTranslation(String text) {
  final t = text.replaceAll(_edgeEllipsis, '').replaceAll(_spaces, ' ').trim();
  return t.isEmpty ? text.trim() : t;
}

/// Fin de phrase suivie d'un espace (point, ?, !, …, et leurs formes CJK).
final RegExp _sentenceEnd = RegExp(r'(?<=[.!?…。！？])\s+');

/// Corrige une traduction qui répète la même phrase (« Je ne sais pas. » →
/// « I don't know. I don't know. », défaut du traducteur de Firefox sur les
/// répliques courtes) : une phrase répétée juste après elle-même est retirée,
/// sauf si l'original répète déjà sa phrase (« Non. Non. »).
String removeRepeatedSentences(String source, String translated) {
  List<String> split(String t) =>
      [for (final p in t.trim().split(_sentenceEnd)) if (p.trim().isNotEmpty) p.trim()];
  bool repeats(List<String> parts) {
    for (var i = 1; i < parts.length; i++) {
      final a = normalizeForCompare(parts[i - 1]);
      if (a.isNotEmpty && a == normalizeForCompare(parts[i])) return true;
    }
    return false;
  }

  final out = split(translated);
  if (out.length < 2 || !repeats(out) || repeats(split(source))) return translated;
  final kept = <String>[];
  for (final p in out) {
    if (kept.isNotEmpty && normalizeForCompare(kept.last) == normalizeForCompare(p)) continue;
    kept.add(p);
  }
  return kept.join(' ');
}

/// Version « simplifiée » d'un texte pour comparer deux lectures de l'OCR :
/// minuscules, sans accents ni ponctuation.
String normalizeForCompare(String text) {
  final lower = text.toLowerCase();
  final sb = StringBuffer();
  for (final rune in lower.runes) {
    final ch = String.fromCharCode(rune);
    sb.write(_accents[ch] ?? ch);
  }
  return sb.toString().replaceAll(_nonAlnum, ' ').trim();
}

/// Ressemblance entre deux textes, de 0 (rien à voir) à 1 (identiques).
double similarity(String a, String b) {
  if (a == b) return 1;
  if (a.isEmpty || b.isEmpty) return 0;
  final d = _levenshtein(a, b);
  return 1 - d / math.max(a.length, b.length);
}

int _levenshtein(String a, String b) {
  var prev = List<int>.generate(b.length + 1, (i) => i);
  var cur = List<int>.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    cur[0] = i;
    final ca = a.codeUnitAt(i - 1);
    for (var j = 1; j <= b.length; j++) {
      final cost = ca == b.codeUnitAt(j - 1) ? 0 : 1;
      cur[j] = math.min(math.min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost);
    }
    final tmp = prev;
    prev = cur;
    cur = tmp;
  }
  return prev[b.length];
}
