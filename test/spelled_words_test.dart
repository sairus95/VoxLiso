// Mots mal lus ou épelés par la voix (demande du 19/12/2026 : « certains mots
// sont mal lus ou épelés »). Avec les vrais dictionnaires de l'application.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:voxliso/apostrophes.dart';
import 'package:voxliso/language_detector.dart';
import 'package:voxliso/punctuation.dart';
import 'package:voxliso/speech_text.dart';
import 'package:voxliso/spell_fixer.dart';
import 'package:voxliso/text_tools.dart';
import 'package:voxliso/word_learner.dart';

WordList _dict(String lang) => WordList.fromWords(const LineSplitter()
    .convert(utf8.decode(gzip.decode(File('assets/dict/$lang.txt.gz').readAsBytesSync()))));

void main() {
  final fr = _dict('fr');
  final en = _dict('en');

  group('Apostrophe perdue', () {
    test('« j ai », « C est » : la lettre seule n\'est plus dite', () {
      expect(restoreApostrophes('Je crois que j ai raison.', lang: 'fr', dict: fr), "Je crois que j'ai raison.");
      expect(restoreApostrophes('C est pas grave.', lang: 'fr', dict: fr), "C'est pas grave.");
      expect(restoreApostrophes('Il n y a rien.', lang: 'fr', dict: fr), "Il n'y a rien.");
      // Sans dictionnaire aussi.
      expect(restoreApostrophes('Tu sais qu il ment.', lang: 'fr'), "Tu sais qu'il ment.");
    });
    test('élision collée : « Cest », « jarrive », « daccord »', () {
      expect(restoreApostrophes('Cest pas grave, jarrive.', lang: 'fr', dict: fr), "C'est pas grave, j'arrive.");
      expect(restoreApostrophes("Bon, daccord.", lang: 'fr', dict: fr), "Bon, d'accord.");
    });
    test('mot coupé après sa 1re lettre : recollé, pas d\'élision', () {
      expect(restoreApostrophes('Je s ais pas.', lang: 'fr', dict: fr), 'Je sais pas.');
    });
    test('« a t il » → « a-t-il »', () {
      expect(restoreApostrophes('Pourquoi a t il fait ça ?', lang: 'fr', dict: fr), 'Pourquoi a-t-il fait ça ?');
    });
    test('vrais mots et noms : pas touchés', () {
      for (final s in ['Allez Lamar, on y va.', 'Bonjour M Henri.', 'Il y a tout ça.', 'Mais son ami dit non.']) {
        expect(restoreApostrophes(s, lang: 'fr', dict: fr), s);
      }
      // Pas d'élision en allemand.
      expect(restoreApostrophes('Ich bin d a.', lang: 'de'), 'Ich bin d a.');
    });
    test('anglais : « I m », « don t », « dont », « Im »', () {
      expect(restoreApostrophes("I m sure you re right, don t worry.", lang: 'en', dict: en),
          "I'm sure you're right, don't worry.");
      expect(restoreApostrophes('Dont go, Im here.', lang: 'en', dict: en), "Don't go, I'm here.");
      expect(restoreApostrophes('Its well known.', lang: 'en', dict: en), 'Its well known.');
      // Banc d'essai : « It d0esn't » n'est pas « It'd » + « 0esn't ».
      expect(restoreApostrophes("It d0esn't matter.", lang: 'en', dict: en), "It d0esn't matter.");
    });
    test('fait partie de la réparation de la ponctuation', () {
      expect(fixPunctuation('Je crois que j ai raison.', lang: 'fr', dict: fr), "Je crois que j'ai raison.");
    });
  });

  group('Mots collés, lettres espacées, chiffres', () {
    test('police aux lettres espacées : « J e n e s a i s p a s » → mots', () {
      expect(SpellFixer.fix('J e n e s a i s p a s', fr, lang: 'fr'), 'Je ne sais pas');
      // Sigle et mots d'une lettre : laissés.
      expect(SpellFixer.fix('Il y a à manger.', fr, lang: 'fr'), 'Il y a à manger.');
    });
    test('plusieurs mots collés : « tuvasbien » → « tu vas bien »', () {
      expect(SpellFixer.fix('tuvasbien', fr, lang: 'fr'), 'tu vas bien');
      expect(SpellFixer.fix('jenesaispas', fr, lang: 'fr'), 'je ne sais pas');
      // Un long mot abîmé n'est pas coupé en morceaux.
      expect(SpellFixer.fix('naturellment', fr, lang: 'fr'), isNot(contains(' ll ')));
    });
    test('plusieurs chiffres à la place de lettres : « c0ul0ir », « c0rnment »', () {
      expect(SpellFixer.fix('c0ul0ir', fr, lang: 'fr'), 'couloir');
      expect(SpellFixer.fix('c0rnment', fr, lang: 'fr'), 'comment');
      expect(SpellFixer.fix('Le 1er mai à 10h30.', fr, lang: 'fr'), 'Le 1er mai à 10h30.');
    });
    test('une lettre lue pour une autre : « maisom » → « maison »', () {
      expect(SpellFixer.fix('Je rentre à la maisom.', fr, lang: 'fr'), 'Je rentre à la maison.');
      // Un nom n'est pas changé ainsi.
      expect(SpellFixer.fix('Je vois Maisom.', fr, lang: 'fr'), 'Je vois Maisom.');
      expect(SpellFixer.fix('bonjoir', fr, lang: 'fr'), 'bonjour');
      // Pas pour juger un mot à apprendre.
      expect(SpellFixer.fix('bonjoir', fr, substitutions: false), 'bonjoir');
    });
  });

  group('Voix : plus rien d\'épelé', () {
    test('chiffre au milieu d\'un mot', () {
      expect(speakableText('Tu as vu s0n frère ?', lang: 'fr'), 'Tu as vu son frère ?');
      expect(speakableText('Il faut l1re ça.', lang: 'fr'), 'Il faut lire ça.');
      expect(speakableText('1l est là.', lang: 'fr'), 'Il est là.');
      expect(speakableText('Le 1er mai à 10h30, mode 4x4.', lang: 'fr'), 'Le 1er mai à 10h30, mode 4x4.');
    });
    test('petit mot sans voyelle retiré, abréviations et onomatopées gardées', () {
      expect(speakableText('Tu viens rn ce soir ?', lang: 'fr'), 'Tu viens ce soir ?');
      expect(speakableText('Hmm, Mme Durand. Pfffff !', lang: 'fr'), 'Hmm, Mme Durand. Pff !');
      expect(speakableText('Le FBI et la TV.', lang: 'fr'), 'Le FBI et la TV.');
      // Tchèque : des mots sans voyelle existent.
      expect(speakableText('Vlk a prst.', lang: 'cs'), 'Vlk a prst.');
    });
    test('lettres pleine largeur, ligatures, lettres cyrilliques déguisées', () {
      expect(foldLookalikes('ｏｕｉ, ﬁni'), 'oui, fini');
      expect(foldLookalikes('Сomment ?'), 'Comment ?'); // С cyrillique
      expect(foldLookalikes('Привет'), 'Привет');
      expect(foldLookalikes('Ｏｋ？'), 'Ok？');
      expect(subtitleParts(['ﬁni, ｏｕｉ.']), ['fini, oui.']);
    });
  });

  group('Export des mots appris du 19/12 (jeu vidéo à la caméra)', () {
    test('lettres vietnamiennes à la place des accents français', () {
      const pairs = {
        'prết': 'prêt', 'arrếte': 'arrête', 'cộté': 'côté', 'qưelle': 'quelle',
        'télėphone': 'téléphone', 'dėjà': 'déjà', 'bientột': 'bientôt', 'ếtes': 'êtes',
      };
      pairs.forEach((read, right) => expect(foldLookalikes(read), right));
      expect(subtitleParts(['Enchantề.']), ['Enchantê.']);
      expect(SpellFixer.fix('Enchantê.', fr, lang: 'fr'), 'Enchanté.');
      expect(normalizeForCompare('prết'), normalizeForCompare('prêt'));
    });
    test('apostrophe lue comme une lettre, « à » collé', () {
      expect(restoreApostrophes('Ciest pas grave, jfai compris.', lang: 'fr', dict: fr),
          "C'est pas grave, j'ai compris.");
      expect(restoreApostrophes('Il y a rien aouvrir ici.', lang: 'fr', dict: fr), 'Il y a rien à ouvrir ici.');
      // « aprendre » est « apprendre » mal lu, pas « à prendre ».
      expect(restoreApostrophes('Tu dois aprendre.', lang: 'fr', dict: fr), 'Tu dois aprendre.');
    });
    test('« nême » → « même »', () {
      expect(SpellFixer.fix('Quand nême.', fr, lang: 'fr'), 'Quand même.');
    });
    test('erreurs apprises qui perdaient l\'élision : ni apprises, ni appliquées, ni partagées', () {
      expect(WordLearner.elisionGlueFix('fr', 'jadore', 'adore', fr), isTrue);
      expect(WordLearner.elisionGlueFix('fr', 'nimporte', 'importe', null), isTrue);
      expect(WordLearner.elisionGlueFix('fr', 'aouvrir', 'ouvrir', null), isTrue);
      expect(WordLearner.elisionGlueFix('fr', 'ciest', 'cest', fr), isTrue);
      expect(WordLearner.elisionGlueFix('fr', 'jfai', 'jai', null), isTrue);
      // Vraies erreurs de lecture : gardées.
      expect(WordLearner.elisionGlueFix('fr', 'blen', 'bien', fr), isFalse);
      expect(WordLearner.elisionGlueFix('fr', 'larnar', 'lamar', fr), isFalse);
      expect(WordLearner.elisionGlueFix('de', 'jadore', 'adore', null), isFalse);
    });
  });

  group('2e export du 19/12 (v1.1.035)', () {
    test('« œ » lu « ce » : « sceur » → « soeur »', () {
      expect(SpellFixer.fix('Ma sceur est là.', fr, lang: 'fr'), 'Ma soeur est là.');
    });
    test('« à » collé à la fin d\'un mot ou d\'un nom', () {
      expect(restoreApostrophes('Merci Donnieà demain.', lang: 'fr', dict: fr), 'Merci Donnie à demain.');
      expect(restoreApostrophes('Il est déjà là.', lang: 'fr', dict: fr), 'Il est déjà là.');
    });
    test('erreurs apprises périmées ou qui collaient « à » : ignorées', () {
      expect(WordLearner.ignoredFix('fr', 'prết', 'prêt', null), isTrue);
      expect(WordLearner.ignoredFix('fr', 'donnieà', 'donnie', null), isTrue);
      expect(WordLearner.ignoredFix('fr', 'blen', 'bien', fr), isFalse);
    });
  });

  group('Langue : un sous-titre en mots de la langue la garde', () {
    test('mots français : pas pris pour de l\'italien', () {
      final share = LanguageDecision.knownShare('Allez, Lucia, on y va maintenant.', fr);
      expect(share, isNotNull);
      expect(share!, greaterThanOrEqualTo(LanguageDecision.dictGuard));
      final d = LanguageDecision('fr');
      expect(d.update('Allez, Lucia, on y va maintenant.', {'it': 0.95}, currentShare: share), 'fr');
      // Sans dictionnaire : comme avant.
      expect(LanguageDecision('fr').update('Allez, Lucia, on y va maintenant.', {'it': 0.95}), 'it');
    });
    test('vraie autre langue, et l\'anglais : le changement reste possible', () {
      final es = LanguageDecision.knownShare('No sé qué hacer con esto, de verdad.', fr);
      expect(es!, lessThan(LanguageDecision.dictGuard));
      expect(LanguageDecision('fr').update('I really do not know what to do', {'en': 0.95}, currentShare: 1.0), 'en');
    });
  });
}
