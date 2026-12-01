import 'misread.dart' show describeChanges;
import 'phrase_book.dart';
import 'punctuation.dart';
import 'spell_fixer.dart';
import 'word_learner.dart';

/// Corrections d'un sous-titre avant la voix, dans l'ordre de l'application
/// (01/12/2026 : partagées par l'écran de lecture et le banc d'essai, pour que
/// le banc d'essai mesure exactement ce que fait VoxLiso) :
///
/// 1. ponctuation mal lue (`fixPunctuation`) ;
/// 2. erreurs de lecture apprises (`WordLearner.applyFixes`), si [learner] ;
/// 3. si [spellFix] : bouts de phrase connus ([phrases]), puis correction mot
///    par mot avec le contexte (`SpellFixer.fix`).
///
/// L'apprentissage lui-même (`WordLearner.observe`) se fait à part, sur le
/// texte lu avant ces corrections.
Corrected correctSegments(
  List<String> segments, {
  required String lang,
  WordList? dict,
  WordLearner? learner,
  PhraseBook? phrases,
  bool spellFix = true,
}) {
  final changes = <String>[];
  final applied = <(String, String)>[];
  final counts = <String, int>{};
  List<String> step(String label, List<String> before, String Function(String) f) {
    final after = [for (final t in before) f(t)];
    for (var i = 0; i < before.length; i++) {
      final c = describeChanges(label, before[i], after[i]);
      changes.addAll(c);
      if (c.isNotEmpty) counts[label] = (counts[label] ?? 0) + c.length;
    }
    return after;
  }

  var segs = step(kPunctuation, segments, (t) => fixPunctuation(t, lang: lang, dict: dict));
  if (dict != null && learner != null && learner.enabled) {
    final before = segs;
    segs = step(kLearnedFix, segs, (t) => learner.applyFixes(lang, t, dict: dict));
    for (var i = 0; i < segs.length; i++) {
      final a = before[i].split(_space), b = segs[i].split(_space);
      if (a.length != b.length) continue;
      for (var k = 0; k < a.length; k++) {
        if (a[k] != b[k]) applied.add((a[k].replaceAll(_notLetter, ''), b[k].replaceAll(_notLetter, '')));
      }
    }
  }
  if (spellFix && dict != null) {
    if (phrases != null) segs = step(kPhrase, segs, (t) => phrases.fix(t, dict));
    final context = learner?.contextFor(lang);
    segs = step(kCorrection, segs, (t) => SpellFixer.fix(t, dict, lang: lang, context: context));
  }
  return Corrected(segs, changes, applied, counts);
}

/// Noms des étapes (dans [Corrected.changes] et [Corrected.counts]).
const String kPunctuation = 'ponctuation';
const String kLearnedFix = 'erreur apprise';
const String kPhrase = 'bout de phrase';
const String kCorrection = 'correction';

final RegExp _space = RegExp(r'\s+');
final RegExp _notLetter = RegExp(r'[^\p{L}]', unicode: true);

/// Résultat de [correctSegments].
class Corrected {
  Corrected(this.segments, this.changes, this.applied, this.counts);

  /// Répliques corrigées.
  final List<String> segments;

  /// Corrections faites, une par mot (« correction : pais → pas »).
  final List<String> changes;

  /// Erreurs apprises appliquées (mal lu, bon mot).
  final List<(String, String)> applied;

  /// Étape -> nombre de mots changés.
  final Map<String, int> counts;
}
