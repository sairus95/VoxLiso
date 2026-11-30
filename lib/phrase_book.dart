import 'language_model.dart';
import 'reading_vote.dart';
import 'spell_fixer.dart';
import 'text_tools.dart';

/// Reconnaissance des bouts de phrase et des enchaînements de mots
/// (30/11/2026 : « intégrer la reconnaissance de bout de phrase ou
/// d'enchaînement de mots »).
///
/// Au lieu de corriger mot par mot, VoxLiso reconnaît des **morceaux de phrase
/// connus** et s'en sert pour réparer un mot mal lu à l'intérieur :
///
/// 1. **Expressions courantes des dialogues** ([kExpressions] : « qu'est-ce que
///    tu fais », « je ne sais pas », « I don't know »…) et **suites de 3 mots**
///    de la base de départ ([BaseLanguageModel]). Si un morceau du sous-titre
///    est identique à l'une d'elles sauf **un mot inconnu** qui lui ressemble,
///    ce mot est remplacé : « qu'est-ce qne tu fais » -> « que ». Les autres
///    mots, bien lus, servent d'ancres (2 au moins).
/// 2. **Mots coupés en deux** par la lecture : « aujour d'hui » -> « aujourd'hui »,
///    si l'un des morceaux est inconnu et que les deux recollés forment un mot
///    courant.
///
/// Prudence : un mot du dictionnaire n'est jamais changé (sauf quelques fautes
/// d'accent fréquentes dans les sous-titres, [_notWords], et seulement à
/// l'intérieur d'une expression : « ca va » -> « ça va ») ; un morceau qui est
/// déjà une expression connue n'est pas touché ; jamais à travers une fin de
/// phrase ; en cas d'hésitation entre deux corrections, rien n'est changé.
class PhraseBook {
  PhraseBook._(this.lang);

  final String lang;

  /// Morceau (formes simplifiées, avec « * » à la place d'un mot) -> phrases.
  final Map<String, List<_Phrase>> _byGap = {};

  /// Morceaux connus tels quels (formes simplifiées) : on n'y touche pas…
  final Set<String> _exact = {};

  /// … sauf pour remettre les accents d'une expression courante.
  final Map<String, _Phrase> _curated = {};

  /// Construit le répertoire d'une langue : expressions courantes, puis suites
  /// de 3 mots de la base de départ (si la langue en a une).
  static PhraseBook build(String lang, {BaseLanguageModel? base}) {
    final book = PhraseBook._(lang);
    for (final e in kExpressions[lang] ?? const <String>[]) {
      final words = e.split(' ');
      book._add(_Phrase([for (final w in words) normalizeForCompare(w)], words, curated: true));
    }
    base?.triples.forEach((key, strength) {
      final norms = key.split('|');
      book._add(_Phrase(norms, null, strength: strength));
    });
    return book;
  }

  bool get isEmpty => _exact.isEmpty;

  void _add(_Phrase p) {
    if (p.norms.isEmpty || p.norms.any((n) => n.isEmpty)) return;
    final key = p.norms.join('|');
    _exact.add(key);
    if (p.curated) _curated.putIfAbsent(key, () => p);
    if (p.norms.length < 2) return;
    // Il faut au moins deux mots bien lus autour du mot réparé.
    if (p.norms.length < 3) return;
    for (var i = 0; i < p.norms.length; i++) {
      final key = [for (var j = 0; j < p.norms.length; j++) j == i ? '*' : p.norms[j]].join('|');
      _byGap.putIfAbsent(key, () => []).add(p);
    }
  }

  static final RegExp _tokenRe = RegExp(r'\S+');
  static final RegExp _coreRe = RegExp(r'^([^\p{L}\p{N}]*)(.*?)([^\p{L}\p{N}]*)$', unicode: true);
  static final RegExp _sentenceEnd = RegExp(r'[.!?…]');

  /// Fautes d'accent fréquentes dans les sous-titres, présentes dans les
  /// dictionnaires (tirés de sous-titres) mais qui ne sont pas des mots : on
  /// les répare à l'intérieur d'une expression connue.
  static const Map<String, Set<String>> _notWords = {
    'fr': {'ca', 'desole', 'desolee', 'deja', 'voila', 'tres', 'apres', 'etre'},
  };

  /// Répare les bouts de phrase de [text] (voir la classe).
  String fix(String text, WordList dict) {
    final tokens = [
      for (final m in _tokenRe.allMatches(text)) _Token.parse(m.group(0)!, m.start, m.end),
    ];
    if (tokens.length < 2) return text;
    final notWords = _notWords[lang] ?? const <String>{};
    bool known(_Token t) =>
        !notWords.contains(t.norm) && ReadingVote.isKnownWord(t.core, dict);
    var changed = false;

    // 1. Mots coupés en deux.
    for (var i = 0; i + 1 < tokens.length; i++) {
      final a = tokens[i], b = tokens[i + 1];
      if (a.removed || a.core.isEmpty || b.core.isEmpty || a.after.isNotEmpty || b.before.isNotEmpty) {
        continue;
      }
      if (known(a) && known(b)) continue;
      final joined = (a.core + b.core).toLowerCase();
      if (joined.runes.length < 5) continue;
      final r = dict.rank[joined];
      if (r == null || r >= 20000) continue;
      a.core = _shape(joined, a.core);
      a.norm = normalizeForCompare(a.core);
      a.after = b.after;
      a.end = b.end;
      b.removed = true;
      changed = true;
    }
    final live = [for (final t in tokens) if (!t.removed && t.core.isNotEmpty) t];

    // 2. Morceaux de phrase connus, du plus long au plus court.
    var i = 0;
    while (i < live.length) {
      var fixedHere = false;
      for (var len = 6; len >= 1 && !fixedHere; len--) {
        if (i + len > live.length) continue;
        final window = live.sublist(i, i + len);
        // Pas à travers une fin de phrase (sauf après le dernier mot).
        if (window.take(len - 1).any((t) => _sentenceEnd.hasMatch(t.after))) continue;
        final norms = [for (final t in window) t.norm];
        final key = norms.join('|');
        if (_exact.contains(key)) {
          // Déjà juste aux accents près : on remet ceux d'une expression
          // courante, seulement sur les mots qui n'en sont pas (« ca » -> « ça »).
          final p = _curated[key];
          if (p != null) {
            for (var j = 0; j < len; j++) {
              final w = window[j], shown = p.words![j];
              if (known(w) || shown.toLowerCase() == w.core.toLowerCase()) continue;
              w.core = _shape(shown, w.core);
              changed = fixedHere = true;
            }
          }
          if (fixedHere) break;
          continue;
        }
        if (len < 3) continue; // il faut deux mots bien lus autour du mot réparé
        _Choice? best;
        var ambiguous = false;
        for (var j = 0; j < len; j++) {
          final w = window[j];
          final gapKey = [for (var k = 0; k < len; k++) k == j ? '*' : norms[k]].join('|');
          for (final p in _byGap[gapKey] ?? const <_Phrase>[]) {
            final target = p.norms[j];
            if (known(w)) continue; // un mot du dictionnaire n'est jamais changé
            final shown = p.words?[j] ?? _spelled(target, dict);
            if (shown == null || shown.toLowerCase() == w.core.toLowerCase()) continue;
            final a = w.norm.replaceAll(' ', ''), b = target.replaceAll(' ', '');
            final sim = similarity(a, b);
            final maxLen = a.length > b.length ? a.length : b.length;
            final edits = ((1 - sim) * maxLen).round();
            if (sim < 0.5 || edits > (maxLen ~/ 3).clamp(1, 3)) continue;
            final score = sim + (p.curated ? 0.15 : 0) + 0.03 * len + 0.02 * p.strength;
            final choice = _Choice(j, shown, score);
            if (best == null || score > best.score + 1e-9) {
              best = choice;
              ambiguous = false;
            } else if ((score - best.score).abs() <= 1e-9 &&
                (choice.index != best.index || choice.word.toLowerCase() != best.word.toLowerCase())) {
              ambiguous = true;
            }
          }
        }
        if (best != null && !ambiguous) {
          final t = window[best.index];
          t.core = _shape(best.word, t.core);
          t.norm = normalizeForCompare(t.core);
          changed = true;
          fixedHere = true;
        }
      }
      i++;
    }
    if (!changed) return text;

    // Texte rendu : espaces et ponctuation d'origine, mots réparés.
    final out = StringBuffer();
    var last = 0;
    for (final t in tokens) {
      if (t.removed) continue;
      out.write(text.substring(last, t.start));
      out.write('${t.before}${t.core}${t.after}');
      last = t.end;
    }
    out.write(text.substring(last));
    return out.toString();
  }

  /// Orthographe d'un mot du dictionnaire à partir de sa forme simplifiée.
  static String? _spelled(String norm, WordList dict) {
    if (norm.contains(' ')) return null;
    if (dict.contains(norm)) return norm;
    return dict.byNorm[norm];
  }

  /// [word] avec les majuscules de [original].
  static String _shape(String word, String original) {
    if (original.length > 1 && original == original.toUpperCase() && original != original.toLowerCase()) {
      return word.toUpperCase();
    }
    final first = original.substring(0, 1);
    if (first != first.toLowerCase()) return word[0].toUpperCase() + word.substring(1);
    return word;
  }
}

class _Phrase {
  _Phrase(this.norms, this.words, {this.curated = false, this.strength = 1});

  /// Formes simplifiées des mots.
  final List<String> norms;

  /// Orthographe des mots (expressions courantes) ; null pour la base de départ.
  final List<String>? words;
  final bool curated;
  final int strength;
}

class _Choice {
  _Choice(this.index, this.word, this.score);
  final int index;
  final String word;
  final double score;
}

class _Token {
  _Token(this.before, this.core, this.after, this.start, this.end) : norm = normalizeForCompare(core);

  static _Token parse(String raw, int start, int end) {
    final m = PhraseBook._coreRe.firstMatch(raw)!;
    return _Token(m.group(1)!, m.group(2)!, m.group(3)!, start, end);
  }

  final String before;
  String core;
  String after;
  final int start;
  int end;
  String norm;
  bool removed = false;
}

/// Expressions courantes des dialogues, par langue (écrites pour VoxLiso).
/// Mots séparés par des espaces ; apostrophes et traits d'union dans les mots.
/// Pas d'expression qui commence par un mot dont la forme sans accent est un
/// autre mot juste (« a demain » / « à demain ») : la réparation ne doit
/// jamais changer une phrase correcte.
const Map<String, List<String>> kExpressions = {
  'fr': [
    "s'il vous plaît", "s'il te plaît", "qu'est-ce que", "qu'est-ce qui", "qu'est-ce que c'est",
    "qu'est-ce que tu fais", "qu'est-ce que vous faites", "qu'est-ce qui se passe",
    "qu'est-ce qui t'arrive", "qu'est-ce qu'il y a", "est-ce que tu", "est-ce que vous",
    "je ne sais pas", "je sais pas", "je ne comprends pas", "je ne peux pas", "je ne veux pas",
    "je ne crois pas", "je ne pense pas", "il n'y a pas", "il n'y a rien", "il y a",
    "ça va", "ça va aller", "ça va pas", "ça suffit", "c'est ça", "comme ça", "pas ça",
    "c'est pas grave", "ce n'est pas", "c'est pas vrai", "tout à l'heure", "tout de suite",
    "tout le monde", "c'est-à-dire", "d'accord", "aujourd'hui", "peut-être", "quelque chose",
    "n'importe quoi", "pas de problème", "je suis désolé", "je suis désolée", "désolé",
    "merci beaucoup", "bien sûr", "tu sais", "tu vois", "je t'aime", "je vous en prie",
    "comment ça va", "bonne nuit", "bonne chance", "laisse-moi", "attends-moi", "écoute-moi",
    "regarde-moi", "on y va", "allons-y", "je m'en fiche", "ça m'est égal", "en fait",
    "au revoir", "déjà", "voilà", "désolée", "très bien", "après ça", "être là", "il faut que",
    "je dois y aller", "qu'est-ce que tu veux", "où tu vas", "tu es où",
  ],
  'en': [
    "i don't know", "i'm sorry", "i'm not", "i'm fine", "i can't", "i don't think so",
    "what's going on", "what are you doing", "what do you want", "what's wrong",
    "are you okay", "are you sure", "come on", "let's go", "thank you", "thank you very much",
    "of course", "you know", "i love you", "oh my god", "what the hell", "i'll be right back",
    "i don't care", "i don't understand", "don't worry", "get out", "shut up", "excuse me",
    "see you later", "good night", "good morning", "how are you", "what happened",
    "where are you", "who are you", "it's okay", "it's fine", "that's right", "i'm going to",
    "i want to", "do you want", "i have to", "you have to", "i'm here", "leave me alone",
    "right now", "all right", "i mean", "what's your name", "i told you", "you're right",
    "i didn't", "i haven't", "it doesn't matter", "i can't believe", "we have to",
    "let me go", "wait a minute", "i'm telling you", "what is it",
  ],
  'de': [
    "ich weiß nicht", "es tut mir leid", "tut mir leid", "was ist los", "was machst du",
    "wie geht's", "wie geht es dir", "alles in ordnung", "ich liebe dich", "vielen dank",
    "danke schön", "bis später", "bis morgen", "gute nacht", "guten morgen",
    "ich habe keine ahnung", "keine ahnung", "lass mich", "lass mich in ruhe", "komm schon",
    "mach dir keine sorgen", "was zum teufel", "was soll das", "ich verstehe nicht",
    "was ist passiert", "wo bist du", "wer bist du", "schon gut", "na gut", "ich glaube nicht",
    "ich muss gehen", "das ist gut", "das ist nicht", "was willst du", "hör mir zu",
    "ich bin's", "natürlich nicht", "einen moment", "ich weiß es nicht", "geht es dir gut",
  ],
  'es': [
    "no lo sé", "lo siento", "lo siento mucho", "qué haces", "qué está pasando", "de acuerdo",
    "por favor", "muchas gracias", "te quiero", "te amo", "no te preocupes", "estás bien",
    "claro que sí", "por supuesto", "déjame en paz", "buenas noches", "buenos días",
    "hasta luego", "hasta mañana", "qué demonios", "qué diablos", "tengo que", "tienes que",
    "no puedo", "no entiendo", "ya lo sé", "dónde estás", "quién eres", "qué ha pasado",
    "qué pasó", "lo que sea", "ahora mismo", "vámonos", "un momento", "no pasa nada",
    "qué te pasa", "cállate", "qué quieres", "escúchame", "mírame",
  ],
  'it': [
    "non lo so", "mi dispiace", "che cosa", "cosa fai", "che succede", "va bene", "d'accordo",
    "per favore", "grazie mille", "ti amo", "ti voglio bene", "non ti preoccupare",
    "stai bene", "certo che sì", "andiamo", "lasciami in pace", "buona notte", "buongiorno",
    "che diavolo", "non posso", "non capisco", "dove sei", "chi sei", "cos'è successo",
    "che c'è", "un attimo", "ho bisogno di", "devo andare", "non importa", "che cosa fai",
    "che cosa vuoi", "ascoltami", "guardami", "sta' zitto", "per niente", "lo so",
  ],
  'pt': [
    "não sei", "eu não sei", "desculpa", "desculpe", "o que é que", "o que se passa",
    "o que aconteceu", "o que estás a fazer", "o que está a fazer", "tudo bem", "está bem",
    "por favor", "muito obrigado", "muito obrigada", "eu te amo", "amo-te", "não te preocupes",
    "não se preocupe", "claro que sim", "vamos embora", "boa noite", "bom dia", "até logo",
    "até amanhã", "não posso", "não percebo", "não entendo", "onde estás", "quem és tu",
    "o que foi", "de acordo", "agora mesmo", "tenho de ir", "tenho que ir", "meu deus",
    "o que queres", "cala-te", "espera aí", "não faz mal", "com licença",
  ],
};
