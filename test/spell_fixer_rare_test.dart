import 'package:flutter_test/flutter_test.dart';
import 'package:voxliso/reading_vote.dart';
import 'package:voxliso/spell_fixer.dart';

/// Suites de mots connues (formes simplifiées).
class _Pairs implements WordContext {
  _Pairs(this.pairs);
  final Set<String> pairs;
  @override
  double follows(String previous, String word) => pairs.contains('$previous $word') ? 1 : 0;
  @override
  double follows3(String first, String second, String word) => 0;
}

/// Dictionnaire : [common] en tête, 2 000 mots de remplissage, puis [rare].
WordList _dict(List<String> common, List<String> rare) {
  String filler(int i) {
    var s = '';
    var n = i;
    do {
      s += String.fromCharCode(0x61 + n % 26);
      n ~/= 26;
    } while (n > 0);
    return 'qx$s';
  }

  return WordList.fromWords([...common, for (var i = 0; i < 2000; i++) filler(i), ...rare]);
}

void main() {
  group('Correction des mots rares et des mots courts (03/12/2026)', () {
    final en = _dict(['to', 'be', 'i', 'me', 'listen', 'he', 'will', 'it'], ['fo', 'bc', 'lie']);
    final pt = _dict(['não', 'sei', 'eu', 'amanhã'], ['nao', 'amanha']);
    final de = _dict(['ich', 'weiß', 'zu', 'spät', 'ruhe', 'gib', 'mir', 'es'], ['weib', 'spat', 'ans', 'gar']);
    final fr = _dict(['se', 'on', 'je', 'ne', 'il', 'qu', 'le', 'a'], []);
    final it = _dict(['le'], ['andro']);

    test('mot rare du dictionnaire, sans doute mal lu : corrigé vers un mot bien plus courant', () {
      expect(SpellFixer.fix('Listen fo me.', en, lang: 'en'), 'Listen to me.');
      expect(SpellFixer.fix('It will bc fine.', en, lang: 'en'), 'It will be fine.');
      expect(SpellFixer.fix('Eu nao sei.', pt, lang: 'pt'), 'Eu não sei.');
      expect(SpellFixer.fix('Até amanha.', pt, lang: 'pt'), 'Até amanhã.');
      expect(SpellFixer.fix('Es ist zu spat.', de, lang: 'de'), 'Es ist zu spät.');
      expect(SpellFixer.fix('Ich weiB es.', de, lang: 'de'), 'Ich weiß es.');
    });

    test('mot rare remplacé seulement si les mots voisins le confirment', () {
      final ctx = _Pairs({'i lie'});
      // « I lie » : le contexte garde « lie » (pas « he »).
      expect(SpellFixer.fix('I lie.', en, lang: 'en', context: ctx), 'I lie.');
      expect(SpellFixer.fix('Listen fo me.', en, lang: 'en', context: _Pairs({'listen to', 'to me'})),
          'Listen to me.');
    });

    test('mots courants, mots appris et noms : jamais touchés', () {
      expect(SpellFixer.fix('Je ne le a.', fr, lang: 'fr'), 'Je ne le a.');
      final learned = _dict(['be', 'it', 'will'], [])..addLearned('bc');
      expect(SpellFixer.fix('It will bc fine.', learned, lang: 'en'), 'It will bc fine.');
      expect(SpellFixer.fix('Ask Fo now.', en, lang: 'en'), 'Ask Fo now.');
    });

    test('mots de 2 lettres mal lus', () {
      expect(SpellFixer.fix('Il sc lève.', fr, lang: 'fr'), 'Il se lève.');
      expect(SpellFixer.fix("Qu'0n parte.", fr, lang: 'fr'), "Qu'on parte.");
      expect(SpellFixer.fix('Il a dit n0.', _dict(['no', 'il', 'a', 'dit'], []), lang: 'es'), 'Il a dit no.');
      expect(SpellFixer.fix('Jo, viens.', fr, lang: 'fr'), 'Jo, viens.');
    });

    test('nom allemand mal lu : « Riihe » -> « Ruhe » ; un prénom reste', () {
      expect(SpellFixer.fix('Gib mir Riihe.', de, lang: 'de'), 'Gib mir Ruhe.');
      expect(SpellFixer.fix('Gib mir Ansgar.', de, lang: 'de'), 'Gib mir Ansgar.');
    });

    test('un prénom en début de phrase n\'est pas coupé en deux mots', () {
      expect(SpellFixer.fix('Leandro, vieni.', it, lang: 'it'), 'Leandro, vieni.');
      expect(SpellFixer.fix('Ansgar, komm.', de, lang: 'de'), 'Ansgar, komm.');
      expect(SpellFixer.fix('Leandro, vieni.', it, lang: 'it', context: _Pairs({'le andro'})), 'Le andro, vieni.');
      // Deux mots très courants collés : coupés.
      expect(SpellFixer.fix('Jesais.', _dict(['je', 'sais'], []), lang: 'fr'), 'Je sais.');
    });
  });

  group('Mots coupés (03/12/2026)', () {
    test('un mot coupé dans une lecture est recollé', () {
      final en = _dict(['hiding', 'listen', 'to', 'me', 'he', 'is'], ['lis']);
      expect(SpellFixer.fix('He is hid ing.', en, lang: 'en'), 'He is hiding.');
      expect(SpellFixer.fix('Lis ten to me.', en, lang: 'en'), 'Listen to me.');
      final fr = _dict(['je', 'avais', 'rien', 'a', 'voir', 'avoir', 'maison', 'son', 'la'], ['mai']);
      expect(SpellFixer.fix("Je n'av ais rien.", fr, lang: 'fr'), "Je n'avais rien.");
      // Deux vrais mots : « a voir » reste ; « mai son » (mot rare + mot) est recollé.
      expect(SpellFixer.fix('Il a voir.', fr, lang: 'fr'), 'Il a voir.');
      expect(SpellFixer.fix('À la mai son.', fr, lang: 'fr'), 'À la maison.');
      expect(SpellFixer.fix('À la mai son.', fr, lang: 'fr', context: _Pairs({'mai son'})), 'À la mai son.');
      final pt = _dict(['rodrigo', 'olá'], []);
      expect(SpellFixer.fix('Olá, Ro drigo.', pt, lang: 'pt'), 'Olá, Rodrigo.');
    });

    test('vote : un mot coupé dans une lecture, entier dans l\'autre', () {
      final en = _dict(['listen', 'to', 'me', 'a', 'la'], ['lis', 'ten']);
      expect(
          ReadingVote.combine([OcrReading('Lis ten to me.'), OcrReading('Listen to me.')], dict: en),
          'Listen to me.');
      final fr = _dict(['à', 'la', 'va'], []);
      expect(ReadingVote.combine([OcrReading('Va àla'), OcrReading('Va à la'), OcrReading('Va à la')], dict: fr),
          'Va à la');
    });
  });
}
