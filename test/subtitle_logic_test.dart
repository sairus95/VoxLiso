import 'dart:math' as math;
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:voxliso/history.dart';
import 'package:voxliso/level.dart';
import 'package:voxliso/exposure_guide.dart';
import 'package:voxliso/language_detector.dart';
import 'package:voxliso/aim_beep.dart';
import 'package:voxliso/zone_profiles.dart';
import 'package:voxliso/languages.dart';
import 'dart:io' show Directory, File, SocketException, ZLibCodec;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect, Size;

import 'package:voxliso/punctuation.dart';
import 'package:voxliso/rate_pacer.dart';
import 'package:voxliso/roi_overlay.dart';
import 'package:voxliso/reading_vote.dart';
import 'package:voxliso/sentence_joiner.dart';
import 'package:voxliso/speech_service.dart';
import 'package:voxliso/speech_text.dart';
import 'package:voxliso/spell_fixer.dart';
import 'package:voxliso/static_filter.dart';
import 'package:voxliso/subtitle_locator.dart';
import 'package:voxliso/subtitle_style.dart';
import 'package:voxliso/subtitle_tracker.dart';
import 'package:voxliso/updater.dart';
import 'package:voxliso/text_tools.dart';
import 'package:voxliso/translator.dart';
import 'package:voxliso/version.dart';
import 'package:voxliso/voices.dart';
import 'package:voxliso/enhance.dart' show rotateGray;
import 'package:voxliso/language_model.dart';
import 'package:voxliso/misread.dart';
import 'package:voxliso/phrase_book.dart';
import 'package:voxliso/word_learner.dart';
import 'package:voxliso/word_pack.dart';
import 'package:voxliso/word_sync.dart';
import 'package:voxliso/zones.dart';

void main() {
  group('cleanSubtitle', () {
    test('retire les descriptions sonores et les symboles', () {
      expect(cleanSubtitle(['♪ [Musique] ♪', 'Bonjour à tous']), 'Bonjour à tous');
      expect(cleanSubtitle(['(rires) Très drôle !']), 'Très drôle !');
    });

    test('sépare les répliques de dialogue', () {
      expect(cleanSubtitle(['- Tu viens ?', '- Non']), 'Tu viens ? Non');
      expect(subtitleParts(['- Tu viens ?', '- Non']), ['Tu viens ?', 'Non']);
      expect(subtitleParts(['- Oui', '- Non']), ['Oui.', 'Non']);
    });

    test('répliques sur une seule ligne', () {
      expect(subtitleParts(['- ¿Vienes? - No, gracias.']), ['¿Vienes?', 'No, gracias.']);
    });

    test('une phrase sur deux lignes reste une seule réplique', () {
      expect(subtitleParts(['Ich habe keine Zeit,', 'weil ich arbeiten muss.']),
          ['Ich habe keine Zeit, weil ich arbeiten muss.']);
    });

    test('un tiret dans une phrase ne coupe pas la réplique', () {
      expect(subtitleParts(['Il est peut-être là - ou pas.']), ['Il est peut-être là - ou pas.']);
    });

    test('joint les lignes d\'une même phrase', () {
      expect(cleanSubtitle(['Ich habe keine Zeit,', 'weil ich arbeiten muss.']),
          'Ich habe keine Zeit, weil ich arbeiten muss.');
    });

    test('prépare le texte pour la traduction', () {
      expect(prepareForTranslation('...et puis il est parti'), 'et puis il est parti');
      expect(prepareForTranslation('Je pense que…'), 'Je pense que');
      expect(prepareForTranslation('Pourquoi ?'), 'Pourquoi ?');
      expect(prepareForTranslation('...'), '...');
    });

    test('écarte le bruit de l\'OCR', () {
      expect(cleanSubtitle(['= : ~ 1 2', '¿Dónde está?']), '¿Dónde está?');
    });
  });

  group('SubtitleTracker', () {
    test('lit une seule fois un sous-titre qui reste affiché', () {
      final t = SubtitleTracker(stableFrames: 2);
      final said = <String>[];
      for (final r in ['Ciao, come stai?', 'Ciao, come stai?', 'Ciao, come stai ?', 'Ciao, corne stai?']) {
        final s = t.push(r);
        if (s != null) said.add(s);
      }
      expect(said, ['Ciao, come stai?']);
    });

    test('attend une lecture stable', () {
      final t = SubtitleTracker(stableFrames: 2);
      expect(t.push('Bonjour'), isNull);
      expect(t.push('Bonjour'), 'Bonjour');
    });

    test('lit le sous-titre suivant', () {
      final t = SubtitleTracker(stableFrames: 2);
      final said = <String>[];
      for (final r in ['Où vas-tu ?', 'Où vas-tu ?', '', 'Je rentre chez moi.', 'Je rentre chez moi.']) {
        final s = t.push(r);
        if (s != null) said.add(s);
      }
      expect(said, ['Où vas-tu ?', 'Je rentre chez moi.']);
    });

    test('sous-titres en direct : ne lit que la partie nouvelle', () {
      final t = SubtitleTracker(stableFrames: 1);
      expect(t.push('Le gouvernement a annoncé'), 'Le gouvernement a annoncé');
      expect(t.push('Le gouvernement a annoncé ce matin une réforme'), 'ce matin une réforme');
      expect(t.push('ce matin une réforme des retraites'), 'des retraites');
    });
  });

  group('LanguageDecision', () {
    test('change tout de suite sur un texte long et sûr', () {
      final d = LanguageDecision('fr');
      expect(d.update('Ich habe heute keine Zeit für dich.', {'de': 0.95}), 'de');
    });

    test('ignore les sous-titres trop courts', () {
      final d = LanguageDecision('fr');
      expect(d.update('Ja.', {'de': 0.99}), 'fr');
    });

    test('ignore les langues non prises en charge', () {
      final d = LanguageDecision('it');
      expect(d.update('Đây là một câu tiếng Việt khá dài.', {'vi': 0.98}), 'it');
    });

    test('lit le néerlandais directement', () {
      final d = LanguageDecision('fr');
      expect(d.update('Dit is een Nederlandse zin hier.', {'nl': 0.98}), 'nl');
    });

    test('reconnaît un court sous-titre chinois', () {
      final d = LanguageDecision('fr');
      expect(d.update('你在做什么？', {'zh': 0.95}), 'zh');
    });

    test('lit l\'anglais directement', () {
      final d = LanguageDecision('fr');
      expect(d.update('This is an English sentence here.', {'en': 0.98}), 'en');
    });

    test('lit le portugais directement', () {
      final d = LanguageDecision('fr');
      expect(d.update('Esta é uma frase em português.', {'pt': 0.98}), 'pt');
    });

    test('reconnaît une autre langue à traduire (vietnamien)', () {
      final d = LanguageDecision('fr', accept: (c) => kOtherLanguages.containsKey(c));
      expect(d.update('Đây là một câu tiếng Việt khá dài.', {'vi': 0.98}), 'vi');
      expect(d.update('Où est la gare, s\'il vous plaît ?', {'fr': 0.97}), 'fr');
    });

    test('ignore « und » (langue indéterminée)', () {
      final d = LanguageDecision('de', accept: (c) => true);
      expect(d.update('xxxx yyyy zzzz wwww', {'und': 1.0}), 'de');
    });

    test('identification moyenne : il faut deux sous-titres de suite', () {
      final d = LanguageDecision('fr');
      expect(d.update('Vamos a la playa', {'es': 0.55}), 'fr');
      expect(d.update('Dónde está mi casa', {'es': 0.6}), 'es');
    });

    test('accepte les codes régionaux', () {
      final d = LanguageDecision('fr');
      expect(d.update('Questa è una frase italiana lunga.', {'it-IT': 0.9}), 'it');
    });

    test('japonais ou chinois « en lettres latines » : jamais pour un texte latin', () {
      final d = LanguageDecision('fr');
      expect(d.update('Allez, viens vite !', {'ja-Latn': 0.9}), 'fr');
      expect(d.update('Allez, viens vite !', {'ja-Latn': 0.9}), 'fr');
      expect(d.update('Ah, mais oui, oui !', {'ja': 0.95, 'zh-Latn': 0.9}), 'fr');
      expect(d.update('Ah, mais oui, oui !', {'ja': 0.95}), 'fr');
      expect(d.update('Ah, mais oui, oui !', {'ja': 0.95}), 'fr');
    });

    test('discussion rapide : deux répliques courtes ne suffisent plus à changer', () {
      final d = LanguageDecision('fr');
      expect(d.update('Allez viens', {'es': 0.6}), 'fr');
      expect(d.update('Allez viens', {'es': 0.6}), 'fr');
      expect(d.update('Allez viens', {'es': 0.6}), 'es');
    });
  });

  group('Lectures en miettes', () {
    test('lettres seules à la suite ou éparpillées', () {
      expect(looksFragmented('J e n e s a i s'), isTrue);
      expect(looksFragmented('Je s ais p as'), isTrue);
      expect(looksFragmented('Il y a un problème.'), isFalse);
      expect(looksFragmented('J. R. R. Tolkien'), isFalse);
      expect(looksFragmented("L' homme est là."), isFalse);
      expect(looksFragmented('你 好 吗'), isFalse);
      expect(looksFragmented('Oui.'), isFalse);
    });
    test('image en miettes ignorée, le vrai sous-titre est dit', () {
      final t = SubtitleTracker(stableFrames: 1);
      expect(t.push('J e n e'), isNull);
      expect(t.push('Je ne sais pas.'), 'Je ne sais pas.');
    });
    test('toujours pareille 3 images de suite : lue quand même', () {
      final t = SubtitleTracker(stableFrames: 1);
      expect(t.push('N o n m e r c i'), isNull);
      expect(t.push('N o n m e r c i'), isNull);
      expect(t.push('N o n m e r c i'), isNotNull);
    });
  });

  group('VoiceCatalog', () {
    VoiceCatalog catalog() => VoiceCatalog()
      ..load([
        {'name': 'fr-ca-x-cab-local', 'locale': 'fr-CA', 'quality': 'very high', 'network_required': '0', 'features': ''},
        {'name': 'fr-fr-x-frc-local', 'locale': 'fr-FR', 'quality': 'high', 'network_required': '0', 'features': ''},
        {'name': 'fr-fr-x-frd-local', 'locale': 'fr-FR', 'quality': 'very high', 'network_required': '0', 'features': ''},
        {'name': 'fr-fr-x-fre-network', 'locale': 'fr-FR', 'quality': 'very high', 'network_required': '1', 'features': ''},
        {'name': 'de-de-x-deb-local', 'locale': 'de-DE', 'quality': 'normal', 'network_required': '0', 'features': 'notInstalled'},
        {'name': 'Amélie', 'locale': 'fr-FR', 'quality': 'enhanced', 'gender': 'female', 'identifier': 'a'},
        {'name': 'Thomas', 'locale': 'fr-FR', 'quality': 'default', 'gender': 'male', 'identifier': 't'},
      ]);

    test('meilleure voix : hors ligne, accent de France, puis qualité', () {
      expect(catalog().best('fr')!.name, 'fr-fr-x-frd-local');
    });

    test('voix non installée ou en ligne écartée du choix automatique', () {
      expect(catalog().best('de'), isNull);
    });

    test('libellés lisibles', () {
      final labels = catalog().labelsFor('fr');
      expect(labels['fr-fr-x-frd-local|fr-FR'], startsWith('Voix 1'));
      expect(labels['Amélie|fr-FR'], contains('Femme'));
      expect(labels['fr-fr-x-fre-network|fr-FR'], contains('internet'));
    });
  });

  group('SubtitleHistory', () {
    test('sauvegarde et relit les entrées, traduction comprise', () {
      final h = SubtitleHistory()
        ..add(HistoryEntry(time: DateTime(2026, 11, 21, 20, 30), text: 'Bonjour', lang: 'fr'))
        ..add(HistoryEntry(
            time: DateTime(2026, 11, 21, 20, 31),
            text: 'Où est la gare ?',
            lang: 'fr',
            original: 'Wo ist der Bahnhof?',
            originalLang: 'de'));
      final copy = SubtitleHistory()..decode(h.encode());
      expect(copy.entries.length, 2);
      expect(copy.last!.original, 'Wo ist der Bahnhof?');
      expect(copy.last!.originalLang, 'de');
      expect(copy.entries.first.time, DateTime(2026, 11, 21, 20, 30));
    });

    test('garde un nombre limité de phrases', () {
      final h = SubtitleHistory();
      for (var i = 0; i < SubtitleHistory.maxEntries + 20; i++) {
        h.add(HistoryEntry(time: DateTime(2026), text: 'Phrase $i', lang: 'fr'));
      }
      expect(h.entries.length, SubtitleHistory.maxEntries);
      expect(h.last!.text, 'Phrase ${SubtitleHistory.maxEntries + 19}');
      final saved = SubtitleHistory()..decode(h.encode());
      expect(saved.entries.length, SubtitleHistory.savedEntries);
    });

    test('données abîmées : historique vide, sans plantage', () {
      final h = SubtitleHistory()..decode('pas du json');
      expect(h.entries, isEmpty);
    });
  });

  group('StaticTextFilter', () {
    test('ignore un texte resté identique plus de 20 s', () {
      var now = DateTime(2026, 11, 22, 20, 0, 0);
      final f = StaticTextFilter(clock: () => now);
      for (var i = 0; i < 25; i++) {
        final fixed = f.update(['FRANCE 2', 'Bonjour à tous']);
        if (i < 20) expect(fixed, isEmpty, reason: 'seconde $i');
        now = now.add(const Duration(seconds: 1));
      }
      // Les sous-titres changent : seule la ligne fixe est ignorée.
      expect(f.update(['FRANCE 2', 'Une nouvelle phrase']), {0});
    });

    test('un sous-titre affiché quelques secondes n\'est jamais fixe', () {
      var now = DateTime(2026, 11, 22, 20, 0, 0);
      final f = StaticTextFilter(clock: () => now);
      for (var i = 0; i < 8; i++) {
        expect(f.update(['Je reviens dans cinq minutes.']), isEmpty);
        now = now.add(const Duration(seconds: 1));
      }
    });

    test('tolère une lecture ratée, pas une longue absence', () {
      var now = DateTime(2026, 11, 22, 20, 0, 0);
      final f = StaticTextFilter(clock: () => now);
      for (var i = 0; i < 15; i++) {
        f.update(['LIVE']);
        now = now.add(const Duration(seconds: 1));
      }
      now = now.add(const Duration(seconds: 2)); // image floue : 2 s sans le texte
      for (var i = 0; i < 5; i++) {
        f.update(['LIVE']);
        now = now.add(const Duration(seconds: 1));
      }
      expect(f.update(['LIVE']), {0});
      now = now.add(const Duration(seconds: 10)); // disparu longtemps : on oublie
      expect(f.update(['LIVE']), isEmpty);
    });

    test('petites erreurs de lecture : même texte fixe', () {
      var now = DateTime(2026, 11, 22, 20, 0, 0);
      final f = StaticTextFilter(clock: () => now);
      for (var i = 0; i < 22; i++) {
        f.update([i.isEven ? 'Le Journal de 20h' : 'Le Journa1 de 20h']);
        now = now.add(const Duration(seconds: 1));
      }
      expect(f.update(['Le Journal de 20h']), {0});
    });
  });

  group('Updater', () {
    test('textes de progression du téléchargement', () {
      expect(Updater.progressText(null), 'Téléchargement…');
      expect(Updater.progressText(0.426), 'Téléchargement : 43 %');
      expect(Updater.pausedText(2), 'En attente du réseau…');
      expect(Updater.pausedText(3), 'En attente du Wi-Fi…');
      expect(Updater.pausedText(99), 'En pause…');
    });
    test('compare les numéros de version', () {
      expect(Updater.isNewer('v1.0.27', '1.0.26'), isTrue);
      expect(Updater.isNewer('v1.0.26', '1.0.26'), isFalse);
      expect(Updater.isNewer('v1.0.9', '1.0.10'), isFalse);
      expect(Updater.isNewer('v1.1.0', '1.0.99'), isTrue);
      expect(Updater.isNewer('v1.1.000', '1.0.127'), isTrue);
      expect(Updater.isNewer('v1.1.010', '1.1.009'), isTrue);
      expect(Updater.isNewer('v1.1.000', '1.1.000'), isFalse);
      expect(Updater.isNewer('v1.0.27', 'dev'), isFalse);
      expect(Updater.parseVersion('v2.3.4'), [2, 3, 4]);
    });
  });

  group('SpellFixer', () {
    final en = WordList.fromWords(['you', 'the', 'come', 'here', 'home', 'modern', 'corn', 'will']);
    final fr = WordList.fromWords(['je', 'la', 'école', 'maison', 'journal', 'demain', 'de', 'à']);

    test('confusions typiques de la lecture', () {
      expect(SpellFixer.fix('Please corne here.', en), 'Please come here.');
      expect(SpellFixer.fix('a rnodern home', en), 'a modern home');
      expect(SpellFixer.fix('Le Journa1 de demain', fr), 'Le Journal de demain');
      expect(SpellFixer.fix('la rnaison', fr), 'la maison');
    });

    test('accents oubliés', () {
      expect(SpellFixer.fix('Je vais à l\'ecole demain.', fr), 'Je vais à l\'école demain.');
    });

    test('ne touche ni aux mots connus, ni aux noms propres, ni aux nombres', () {
      expect(SpellFixer.fix('You will come home.', en), 'You will come home.');
      expect(SpellFixer.fix('Ask Jarvis to come.', en), 'Ask Jarvis to come.');
      expect(SpellFixer.fix('Rendez-vous à 20h30.', fr), 'Rendez-vous à 20h30.');
    });

    test('garde les majuscules', () {
      expect(SpellFixer.fix('CORNE HERE', en), 'COME HERE');
      expect(SpellFixer.fix('Corne here.', en), 'Come here.');
    });

    final fr2 = WordList.fromWords(
        ['je', 'te', 'il', 'vous', 'plaît', 'si', 'gentiment', 'merci', 'plaie', 'pli', 'est']);

    test('« SHte plaí » -> « S\'il te plaît » (retour du 26/11/2026)', () {
      expect(SpellFixer.fix('SHte plaí', fr2, lang: 'fr'), "S'il te plaît");
      expect(SpellFixer.fix('Sh vous plaît.', fr2, lang: 'fr'), "S'il vous plaît.");
      expect(SpellFixer.fix('Merci, sil te plaît.', fr2, lang: 'fr'), "Merci, s'il te plaît.");
      expect(SpellFixer.fix("S'il te plaît", fr2, lang: 'fr'), "S'il te plaît");
      // Seulement devant « te / vous plaît », et seulement en français.
      expect(SpellFixer.fix('Sh, il est là.', fr2, lang: 'fr'), 'Sh, il est là.');
      expect(SpellFixer.fix('SHte plaí', fr2, lang: 'de'), 'SHte plaît'); // « SH » laissé
    });

    test('deux mots collés, accent faux : « sigentimènt » -> « si gentiment »', () {
      expect(SpellFixer.fix('Merci sigentimènt !', fr2), 'Merci si gentiment !');
      expect(SpellFixer.fix('Merci gentimènt.', fr2), 'Merci gentiment.');
    });

    test('lettre perdue : « plaí » -> « plaît » (le mot le plus courant)', () {
      expect(SpellFixer.fix('ça te plaí ?', fr2), 'ça te plaît ?');
    });
  });

  group('SubtitleLocator', () {
    test('place la zone sur le texte qui change, pas sur le logo', () {
      final loc = SubtitleLocator();
      const subs = ['Je pense que tu as raison.', 'Allons-y tout de suite.', 'Où est-il passé ?'];
      for (var i = 0; i < 15; i++) {
        loc.add([
          SeenLine('TF1', const Rect.fromLTRB(0.85, 0.05, 0.95, 0.12)),
          SeenLine(subs[i ~/ 5], const Rect.fromLTRB(0.3, 0.80, 0.7, 0.86)),
        ]);
      }
      final z = loc.result()!;
      expect(z.subtitles, 3);
      expect(z.top, lessThan(0.80));
      expect(z.bottom, greaterThan(0.86));
      expect(z.top, greaterThan(0.6));
      expect(z.left, lessThanOrEqualTo(0.3));
      expect(z.right, greaterThanOrEqualTo(0.7));
    });

    test('rien qui change : pas de zone', () {
      final loc = SubtitleLocator();
      for (var i = 0; i < 10; i++) {
        loc.add([SeenLine('Menu principal', const Rect.fromLTRB(0.3, 0.1, 0.7, 0.15))]);
      }
      expect(loc.result(), isNull);
    });
  });

  group('SentenceJoiner', () {
    test('repère une phrase coupée', () {
      expect(SentenceJoiner.isIncomplete('Je pense que…', 'fr'), isTrue);
      expect(SentenceJoiner.isIncomplete('Je pense que...', 'fr'), isTrue);
      expect(SentenceJoiner.isIncomplete('Je pense que', 'fr'), isTrue);
      expect(SentenceJoiner.isIncomplete('Si tu viens,', 'fr'), isTrue);
      expect(SentenceJoiner.isIncomplete("Il faut qu'", 'fr'), isTrue);
      expect(SentenceJoiner.isIncomplete('I want to', 'en'), isTrue);
      expect(SentenceJoiner.isIncomplete('Ich glaube, dass', 'de'), isTrue);
      expect(SentenceJoiner.isIncomplete('Creo que', 'es'), isTrue);
      expect(SentenceJoiner.isIncomplete('Penso che', 'it'), isTrue);
      expect(SentenceJoiner.isIncomplete('Acho que', 'pt'), isTrue);
    });
    test('laisse les phrases complètes', () {
      expect(SentenceJoiner.isIncomplete('Il fait beau', 'fr'), isFalse);
      expect(SentenceJoiner.isIncomplete('Il fait beau.', 'fr'), isFalse);
      expect(SentenceJoiner.isIncomplete('Tu viens ?', 'fr'), isFalse);
      expect(SentenceJoiner.isIncomplete('Fais-le', 'fr'), isFalse);
      expect(SentenceJoiner.isIncomplete("Va-t'en", 'fr'), isFalse);
      expect(SentenceJoiner.isIncomplete('Je n’en peux plus', 'fr'), isFalse);
      expect(SentenceJoiner.isIncomplete('I think so', 'en'), isFalse);
      expect(SentenceJoiner.isIncomplete('Come on', 'en'), isFalse);
      expect(SentenceJoiner.isIncomplete('Ich rufe dich an', 'de'), isFalse);
      expect(SentenceJoiner.isIncomplete('Acho que não', 'pt'), isFalse);
      expect(SentenceJoiner.isIncomplete('', 'fr'), isFalse);
    });
    test('réunit les deux morceaux', () {
      expect(SentenceJoiner.join('Je pense que…', '…tu as raison.'), 'Je pense que tu as raison.');
      expect(SentenceJoiner.join('Je pense que ...', '... tu as raison.'), 'Je pense que tu as raison.');
      expect(SentenceJoiner.join('Si tu viens,', 'on part.'), 'Si tu viens, on part.');
    });
  });

  group('RatePacer', () {
    test('vitesse normale sans retard', () {
      final p = RatePacer();
      expect(p.next(0), 1.0);
      expect(p.next(5), 1.0);
    });
    test('accélère avec le retard : +40 % pour un sous-titre en attente, +80 % au plus', () {
      final p = RatePacer();
      final a = p.next(50);
      expect(a, greaterThan(1.0));
      expect(a, lessThanOrEqualTo(1.3));
      p.next(80);
      expect(p.next(80), 1.4);
      p.next(300);
      expect(p.next(300), 1.8);
      expect(p.next(1000), 1.8);
    });
    test('monte par paliers et redescend doucement', () {
      final p = RatePacer();
      expect(p.next(300), 1.3); // +30 % au plus d'un coup
      expect(p.next(300), 1.6);
      expect(p.next(0), closeTo(1.5, 1e-9));
      expect(p.next(0), closeTo(1.4, 1e-9));
      p.reset();
      expect(p.factor, 1.0);
    });
  });

  group('ReadingVote', () {
    final dict = WordList.fromWords([
      'je', 'pense', 'que', 'tu', 'as', 'raison', 'il', 'fait', 'beau', 'la', 'maison',
      'à', 'rentre', 'école', 'vu', 'ai', 'le', 'chat', 'est', 'sur', 'table', 'viens', 'non',
    ]);
    test('garde le vrai mot quand deux lectures diffèrent', () {
      expect(
        ReadingVote.combine([
          const OcrReading('Je pense que tu as raisori.'),
          const OcrReading('Je pense gue tu as raison.'),
        ], dict: dict),
        'Je pense que tu as raison.',
      );
    });
    test('la majorité l\'emporte', () {
      expect(
        ReadingVote.combine([
          const OcrReading('Le chat est sur la table'),
          const OcrReading('Le chat est sur la tabie'),
          const OcrReading('Le chat est sur la table'),
        ], dict: dict),
        'Le chat est sur la table',
      );
    });
    test('retire un mot vu dans une seule lecture sur trois', () {
      expect(
        ReadingVote.combine([
          const OcrReading('Il fait beau'),
          const OcrReading('Il fait beau x'),
          const OcrReading('Il fait beau'),
        ], dict: dict),
        'Il fait beau',
      );
    });
    test('accents : la forme du dictionnaire', () {
      expect(
        ReadingVote.combine([
          const OcrReading("Je l'ai vu à l'ecole"),
          const OcrReading("Je l'ai vu à l'école"),
        ], dict: dict),
        "Je l'ai vu à l'école",
      );
    });
    test('sans dictionnaire : la confiance de ML Kit départage', () {
      expect(
        ReadingVote.combine([
          const OcrReading('Hello Jonh', confidence: {'jonh': 0.4}),
          const OcrReading('Hello John', confidence: {'john': 0.95}),
        ]),
        'Hello John',
      );
    });
    test('garde les répliques et le tiret de début', () {
      final t = ReadingVote.combine([
        OcrReading(joinParts(['Tu viens ?', 'Non'], dialogueStart: true)),
        OcrReading(joinParts(['Tu vlens ?', 'Non'], dialogueStart: true)),
      ], dict: dict);
      expect(splitParts(t), ['Tu viens ?', 'Non']);
      expect(startsWithDialogue(t), isTrue);
    });
    test('une seule lecture : inchangée', () {
      expect(ReadingVote.combine([const OcrReading('Bonjour')], dict: dict), 'Bonjour');
      expect(ReadingVote.combine(const []), '');
    });

    test('suivi : lectures en désaccord, une image de plus puis le vote', () {
      final t = SubtitleTracker(stableFrames: 2)..dictionary = () => dict;
      expect(t.push('Je pense que tu as raisori.'), isNull);
      expect(t.push('Je pense gue tu as raison.'), isNull);
      expect(t.push('Je pense que tu as raison.'), 'Je pense que tu as raison.');
    });
    test('suivi : dit le sous-titre même s\'il disparaît pendant qu\'on départage', () {
      final t = SubtitleTracker(stableFrames: 2)..dictionary = () => dict;
      expect(t.push('Il fait beau'), isNull);
      expect(t.push('Il fait bcau'), isNull);
      expect(t.push(''), 'Il fait beau');
    });
    test('suivi : 2e lecture de la même image', () {
      final t = SubtitleTracker(stableFrames: 1)..dictionary = () => dict;
      expect(
        t.push('Je rentre à la rnaison.',
            alternatives: [const OcrReading('Je rentre à la maison.')]),
        isNull,
      );
      expect(t.push(''), 'Je rentre à la maison.');
      expect(t.lastWasFull, isTrue);
    });
    test('suivi : un nouveau sous-titre fait dire celui qui attendait', () {
      final t = SubtitleTracker(stableFrames: 2)..dictionary = () => dict;
      t.push('Il fait beau');
      expect(t.push('Il fait bcau'), isNull);
      expect(t.push('Le chat est sur la table'), 'Il fait beau');
      expect(t.push('Le chat est sur la table'), 'Le chat est sur la table');
    });
  });

  group('Azure Translator', () {
    test('codes de langue', () {
      expect(SubtitleTranslator.azureLang('fr'), 'fr');
      expect(SubtitleTranslator.azureLang('no'), 'nb');
      expect(SubtitleTranslator.azureLang('tl'), 'fil');
      expect(SubtitleTranslator.azureLang('pt'), 'pt');
      expect(SubtitleTranslator.azureLang('pt', target: true), 'pt-pt');
    });
    test('lit la réponse', () {
      const body = '[{"translations":[{"text":"Où est la gare, s\'il vous plaît ?","to":"fr"}]},'
          '{"translations":[{"text":"Merci.","to":"fr"}]}]';
      expect(SubtitleTranslator.parseAzure(body, 2), ["Où est la gare, s'il vous plaît ?", 'Merci.']);
      expect(SubtitleTranslator.parseAzure(body, 3), isNull);
      expect(SubtitleTranslator.parseAzure('{"error":{}}', 1), isNull);
    });
    test('messages d\'erreur', () {
      expect(SubtitleTranslator.azureErrorMessage(401, '{"error":{"code":401000}}'), contains('Clé Azure'));
      expect(SubtitleTranslator.azureErrorMessage(403, '{"error":{"code":403001,"message":"quota"}}'),
          contains('Quota'));
      expect(SubtitleTranslator.azureErrorMessage(429, ''), contains('surchargé'));
      expect(SubtitleTranslator.azureErrorMessage(500, 'oops'), 'Azure a répondu 500.');
    });
  });

  group('Zone miroir', () {
    test('zone en bas : miroir en haut', () {
      final m = mirrorBand(0.62, 0.95)!;
      expect(m.$1, closeTo(0.05, 1e-9));
      expect(m.$2, closeTo(0.38, 1e-9));
    });
    test('zone en haut : miroir en bas', () {
      final m = mirrorBand(0.05, 0.40)!;
      expect(m.$1, closeTo(0.60, 1e-9));
      expect(m.$2, closeTo(0.95, 1e-9));
    });
    test('ne chevauche jamais la zone', () {
      final m = mirrorBand(0.30, 0.95)!;
      expect(m.$1, closeTo(0.05, 1e-9));
      expect(m.$2, closeTo(0.28, 1e-9));
    });
    test('pas de miroir pour une zone qui prend presque toute la hauteur', () {
      expect(mirrorBand(0.05, 0.95), isNull);
    });
  });

  group('Nouvelles langues', () {
    test('codes et écritures', () {
      expect(supportedLanguage('nb-NO')?.code, 'no');
      expect(supportedLanguage('pl')?.label, 'Polski');
      expect(languageFor('ja').script, SubtitleScript.japanese);
      expect(languageFor('ko').script, SubtitleScript.korean);
      expect(languageFor('nl').script, SubtitleScript.latin);
      expect(SubtitleScript.fromName('chinese'), SubtitleScript.chinese);
      expect(SubtitleScript.fromName('???'), SubtitleScript.latin);
      expect(kOtherLanguages.containsKey('nl'), isFalse);
      expect(isReadLanguage('zh'), isTrue);
    });
    test('traduction : codes DeepL et Azure', () {
      expect(SubtitleTranslator.deeplTarget('zh'), 'ZH-HANS');
      expect(SubtitleTranslator.deeplTarget('no'), 'NB');
      expect(SubtitleTranslator.deeplTarget('nl'), 'NL');
      expect(SubtitleTranslator.azureLang('zh'), 'zh-Hans');
    });
    test('comparaison : toutes les écritures', () {
      expect(normalizeForCompare('你好，世界！'), '你好 世界');
      expect(normalizeForCompare('Łódź'), 'lodz');
      expect(normalizeForCompare('Přečtu titulky'), 'prectu titulky');
      expect(similarity(normalizeForCompare('안녕하세요'), normalizeForCompare('안녕하세요!')), 1.0);
    });
    test('temps de parole', () {
      expect(speechWeight('ab'), 2);
      expect(speechWeight('你好'), 6);
      expect(speechWeight('안녕'), 6);
    });
    test('répliques en chinois', () {
      expect(subtitleParts(['－你好', '－再见']), ['你好。', '再见']);
      expect(cleanSubtitle(['我觉得', '你说得对。']), '我觉得你说得对。');
    });
    test('vote caractère par caractère', () {
      expect(ReadingVote.tokens('我觉得 OK 吗'), ['我', '觉', '得', 'OK', '吗']);
      expect(
        ReadingVote.combine(const [
          OcrReading('我觉得你说得对'),
          OcrReading('我觉得你说得封'),
          OcrReading('我觉得你说得对'),
        ]),
        '我觉得你说得对',
      );
      expect(ReadingVote.joinTokens(['Hello', 'world']), 'Hello world');
    });
    test('phrases coupées en chinois', () {
      expect(SentenceJoiner.isIncomplete('我觉得，', 'zh'), isTrue);
      expect(SentenceJoiner.isIncomplete('我觉得你说得对。', 'zh'), isFalse);
      expect(SentenceJoiner.join('我觉得…', '…你说得对。'), '我觉得你说得对。');
    });
  });
  group('Mots raccourcis, phrases coupées', () {
    test('« | » collé à des lettres : I ou l', () {
      expect(cleanSubtitle(['|l est parti.']), 'Il est parti.');
      expect(cleanSubtitle(['|ls arrivent']), 'Ils arrivent');
      expect(cleanSubtitle(['A|ors on y va']), 'Alors on y va');
      expect(cleanSubtitle(["|'homme est là"]), "l'homme est là");
      expect(cleanSubtitle(["|'m here"]), "I'm here");
      expect(cleanSubtitle(['Il faut a||er']), 'Il faut aller');
      expect(cleanSubtitle(['| Bonjour |']), 'Bonjour');
    });

    test('ligne voisine : la 1re ligne d\'un sous-titre qui dépasse de la zone est lue', () {
      const zone = Rect.fromLTRB(0.15, 0.62, 0.85, 0.95);
      final rects = [
        const Rect.fromLTRB(0.30, 0.55, 0.70, 0.61), // 1re ligne, au-dessus de la zone
        const Rect.fromLTRB(0.25, 0.63, 0.75, 0.69), // 2e ligne, dans la zone
        const Rect.fromLTRB(0.40, 0.20, 0.60, 0.26), // texte loin au-dessus
        const Rect.fromLTRB(0.02, 0.70, 0.10, 0.73), // logo à gauche
      ];
      expect(linesInZone(rects, zone), [0, 1]);
    });

    test('ligne voisine : pas une ligne d\'une autre taille ou trop loin', () {
      const line = Rect.fromLTRB(0.25, 0.63, 0.75, 0.69);
      expect(isNeighbourLine(line, const Rect.fromLTRB(0.30, 0.55, 0.70, 0.61)), isTrue);
      expect(isNeighbourLine(line, const Rect.fromLTRB(0.30, 0.45, 0.70, 0.51)), isFalse); // trop loin
      expect(isNeighbourLine(line, const Rect.fromLTRB(0.40, 0.47, 0.60, 0.61)), isFalse); // bien plus haute
      expect(isNeighbourLine(line, const Rect.fromLTRB(0.80, 0.55, 0.95, 0.61)), isFalse); // pas alignée
    });

    test('lecture renforcée : le recadrage contient la ligne qui dépasse de la zone', () {
      const zone = Rect.fromLTRB(0.15, 0.62, 0.85, 0.95);
      const visible = Rect.fromLTRB(0, 0, 1, 1);
      final c = enhancedCrop(zone, [const Rect.fromLTRB(0.08, 0.64, 0.93, 0.70)], visible);
      expect(c.left, lessThan(0.08));
      expect(c.right, greaterThan(0.93));
      final none = enhancedCrop(zone, const [], visible);
      expect(none.left, 0);
      expect(none.right, 1);
      expect(none.top, lessThan(zone.top));
    });

    test('lecture renforcée : une ligne qui touche le bord du recadrage est écartée', () {
      const crop = Rect.fromLTRB(0.13, 0.60, 0.87, 0.97);
      expect(touchesCropEdge(const Rect.fromLTRB(0.13, 0.64, 0.80, 0.70), crop), isTrue);
      expect(touchesCropEdge(const Rect.fromLTRB(0.20, 0.64, 0.868, 0.70), crop), isTrue);
      expect(touchesCropEdge(const Rect.fromLTRB(0.20, 0.64, 0.80, 0.70), crop), isFalse);
      // Bord du recadrage = bord de l'image : la ligne n'est pas coupée par le recadrage.
      expect(touchesCropEdge(const Rect.fromLTRB(0.0, 0.64, 0.8, 0.70), const Rect.fromLTRB(0, 0.6, 1, 0.97)),
          isFalse);
    });

    test('vote : un mot absent de la lecture de référence revient si d\'autres l\'ont lu', () {
      final dict = WordList.fromWords(['je', 'pense', 'que', 'tu', 'as', 'raison', 'mes', 'amis']);
      // Deux lectures renforcées identiques (sans le dernier mot) et une lecture normale complète.
      expect(
        ReadingVote.combine([
          const OcrReading('Je pense que tu as'),
          const OcrReading('Je pense que tu as'),
          const OcrReading('Je pense que tu as raison'),
          const OcrReading('Je pense que tu as raison'),
        ], dict: dict),
        'Je pense que tu as raison',
      );
      expect(
        ReadingVote.combine([
          const OcrReading('pense que tu as raison'),
          const OcrReading('pense que tu as raison'),
          const OcrReading('Je pense que tu as raison'),
        ], dict: dict),
        'Je pense que tu as raison',
      );
      // Un mot parasite vu une seule fois sur trois n'est pas ajouté.
      expect(
        ReadingVote.combine([
          const OcrReading('mes amis'),
          const OcrReading('mes amis'),
          const OcrReading('mes x amis'),
        ], dict: dict),
        'mes amis',
      );
    });

    test('suivi : après un écran vide, un sous-titre est dit en entier', () {
      final t = SubtitleTracker(stableFrames: 1);
      expect(t.push('Tu sais ce que je veux dire'), 'Tu sais ce que je veux dire');
      for (var i = 0; i < 3; i++) {
        t.push('');
      }
      expect(t.push('ce que je veux dire, voilà tout'), 'ce que je veux dire, voilà tout');
    });
  });
  group('Phrases sautées, traductions bizarres', () {
    test('file de la voix : de courts dialogues ne sont plus abandonnés', () {
      // 4 répliques courtes en attente (2 sous-titres) : rien n'est retiré.
      expect(
        SpeechService.toDrop([
          (batch: 1, weight: 8), (batch: 1, weight: 6),
          (batch: 2, weight: 10), (batch: 2, weight: 7), (batch: 3, weight: 12),
        ], SpeechService.maxWaitingChars),
        0,
      );
    });
    test('file de la voix : trop de retard, les plus anciens sous-titres entiers partent', () {
      expect(
        SpeechService.toDrop([
          (batch: 1, weight: 30), (batch: 1, weight: 20),
          (batch: 2, weight: 100), (batch: 3, weight: 120),
        ], 240),
        2, // les deux répliques du sous-titre 1
      );
      // Jamais le dernier sous-titre arrivé, même très long.
      expect(SpeechService.toDrop([(batch: 5, weight: 400)], 240), 0);
      expect(SpeechService.toDrop([(batch: 4, weight: 50), (batch: 5, weight: 400)], 240), 1);
    });

    test('suivi : deux répliques qui se ressemblent sont dites toutes les deux', () {
      final t = SubtitleTracker(stableFrames: 1);
      expect(t.push('Oui, monsieur.'), 'Oui, monsieur.');
      expect(t.push('Non, monsieur.'), 'Non, monsieur.');
    });
    test('suivi : la même réplique, plus tard, est redite', () {
      final t = SubtitleTracker(stableFrames: 1);
      expect(t.push('Non merci.'), 'Non merci.');
      for (var i = 0; i < 12; i++) {
        t.push('Je ne viens pas avec toi ce soir.');
      }
      expect(t.push('Non merci.'), 'Non merci.');
    });
    test('suivi : relu juste après un trou de lecture, pas redit', () {
      final t = SubtitleTracker(stableFrames: 1);
      expect(t.push('Non merci.'), 'Non merci.');
      for (var i = 0; i < 3; i++) {
        t.push('');
      }
      expect(t.push('Non merci.'), isNull);
    });

    test('traduction : pause d\'un moteur en ligne selon l\'erreur', () {
      expect(SubtitleTranslator.pauseAfter(456), const Duration(hours: 6)); // quota DeepL
      expect(SubtitleTranslator.pauseAfter(403), const Duration(hours: 6)); // clé refusée
      expect(SubtitleTranslator.pauseAfter(429), const Duration(seconds: 20));
      expect(SubtitleTranslator.pauseAfter(null), const Duration(minutes: 1)); // réseau
    });

    test('langue : un sous-titre moyen et peu sûr ne fait pas changer seul', () {
      final d = LanguageDecision('en');
      expect(d.update('Bon appétit à tous', {'fr': 0.8}), 'en');
      expect(d.update('Merci beaucoup, madame', {'fr': 0.8}), 'fr');
    });
  });
  test('traduction désactivée par défaut (lecture des sous-titres tels quels)', () {
    expect(kTranslationEnabled, isFalse);
  });

  group('Voix plus naturelle', () {
    test('sous-titre en majuscules remis en minuscules', () {
      expect(speakableText('TU VIENS ? NON, PAS CE SOIR.'), 'Tu viens ? Non, pas ce soir.');
      expect(speakableText("C'EST LE FBI ! OK."), "C'est le FBI ! OK.");
      expect(speakableText("I DON'T KNOW, I'M TIRED.", lang: 'en'), "I don't know, I'm tired.");
      expect(speakableText('ISTANBUL', lang: 'tr'), 'Istanbul');
    });

    test('texte normal et sigle isolé inchangés', () {
      expect(speakableText('Il travaille à la SNCF.'), 'Il travaille à la SNCF.');
      expect(speakableText('OK.'), 'OK.');
      expect(speakableText('NON'), 'Non'); // épelé « N, O, N » avant le 26/11/2026
    });

    test('nom du personnage retiré', () {
      expect(speakableText('JEAN : Tu viens ?'), 'Tu viens ?');
      expect(speakableText('MARIE-CLAIRE: Bonjour.'), 'Bonjour.');
      expect(speakableText('JOHN SMITH: Hello there.'), 'Hello there.');
      expect(speakableText('ATTENTION : la porte.'), 'Attention : la porte.');
      expect(speakableText('OK : on y va.'), 'OK : on y va.');
    });

    test('ponctuation adaptée à la voix', () {
      expect(speakableText('...et puis il est parti.'), 'et puis il est parti.');
      expect(speakableText('Je...je ne sais pas...'), 'Je… je ne sais pas…');
      expect(speakableText('Quoi ?!! Non !!!'), 'Quoi ?! Non !');
      expect(speakableText('Il a dit « demain ».'), 'Il a dit demain.');
      expect(speakableText('UN HOMME EST LÀ.'), 'Un homme est là.');
      expect(speakableText('Oui - enfin, non.'), 'Oui, enfin, non.');
      expect(speakableText('...'), '...');
    });

    test('voix robotiques jamais choisies automatiquement', () {
      final c = VoiceCatalog()
        ..load([
          {'name': 'Eddy', 'locale': 'fr-FR', 'quality': 'default', 'gender': 'male',
            'identifier': 'com.apple.eloquence.fr-FR.Eddy'},
          {'name': 'Albert', 'locale': 'en-US', 'quality': 'default', 'gender': 'male',
            'identifier': 'com.apple.speech.synthesis.voice.Albert'},
          {'name': 'Samantha', 'locale': 'en-US', 'quality': 'default', 'gender': 'female',
            'identifier': 'com.apple.voice.compact.en-US.Samantha'},
          {'name': 'Thomas', 'locale': 'fr-FR', 'quality': 'default', 'gender': 'male',
            'identifier': 'com.apple.voice.compact.fr-FR.Thomas'},
        ]);
      expect(c.best('fr')!.name, 'Thomas');
      expect(c.best('en')!.name, 'Samantha');
      expect(c.labelsFor('fr')['Eddy|fr-FR'], contains('robotique'));
    });
  });
  test('barre de langue : « Auto » et la langue du téléphone', () {
    expect(phoneLanguage('fr-FR').code, 'fr');
    expect(phoneLanguage('de-AT').code, 'de');
    expect(phoneLanguage('nb-NO').code, 'no');
    expect(phoneLanguage('zh-Hans-CN').code, 'zh');
    expect(phoneLanguage('pt-BR').code, 'pt');
    // Téléphone dans une langue que VoxLiso ne lit pas : le français.
    expect(phoneLanguage('ar-EG').code, 'fr');
  });
  group('Sous-titres brefs', () {
    final dict = WordList.fromWords(
        ['non', 'merci', 'je', 'ne', 'sais', 'pas', 'quoi', 'faire']);
    SubtitleTracker tracker() => SubtitleTracker()..dictionary = () => dict;

    test('vu une seule fois, fait de vrais mots : dit quand même', () {
      final t = tracker();
      expect(t.push('Non merci.'), isNull);
      expect(t.push('Je ne sais pas quoi faire.'), 'Non merci.');
    });
    test('image floue vue une seule fois : pas dite', () {
      final t = tracker();
      expect(t.push('Nqn mrc1.'), isNull);
      expect(t.push('Je ne sais pas quoi faire.'), isNull);
    });
    test('début d\'un sous-titre qui apparaît : pas dit à part', () {
      final t = tracker();
      expect(t.push('Je ne sais'), isNull);
      expect(t.push('Je ne sais pas quoi faire.'), isNull);
      expect(t.push('Je ne sais pas quoi faire.'), 'Je ne sais pas quoi faire.');
    });
    test('vu une fois puis écran vide : dit à la 2e image vide', () {
      final t = tracker();
      expect(t.push('Non merci.'), isNull);
      expect(t.push(''), isNull);
      expect(t.push(''), 'Non merci.');
    });
    test('sans dictionnaire : comme avant (deux images)', () {
      final t = SubtitleTracker();
      expect(t.push('Non merci.'), isNull);
      expect(t.push('Je ne sais pas quoi faire.'), isNull);
    });
  });

  group('Temps réel', () {
    final dict = WordList.fromWords([
      'non', 'merci', 'je', 'ne', 'sais', 'pas', 'quoi', 'faire', 'tu', 'viens', 'ce', 'soir',
    ]);
    SubtitleTracker tracker() => SubtitleTracker()
      ..fastClean = true
      ..dictionary = () => dict;

    test('sous-titre net : dit dès la 1re image', () {
      final t = tracker();
      expect(t.push('Je ne sais pas quoi faire.'), 'Je ne sais pas quoi faire.');
      expect(t.push('Je ne sais pas quoi faire.'), isNull);
      expect(t.lastAppearedAt, isNotNull);
    });
    test('lecture douteuse : attend comme avant', () {
      final t = tracker();
      expect(t.push('Je ne sqis pas qvoi faire.'), isNull);
      expect(t.push('Je ne sais pas quoi faire.'), 'Je ne sais pas quoi faire.');
    });
    test('ML Kit peu sûr : attend comme avant', () {
      final t = tracker();
      expect(t.push('Non merci.', confidence: {'non': 0.3, 'merci': 0.4}), isNull);
    });
    test('sans dictionnaire : attend comme avant', () {
      final t = SubtitleTracker()..fastClean = true;
      expect(t.push('Non merci.'), isNull);
      expect(t.push('Non merci.'), 'Non merci.');
    });
    test('deux sous-titres à la suite : le nouveau suit aussitôt', () {
      final t = tracker()..fastClean = false;
      expect(t.push('Non merci.'), isNull); // vu une fois
      t.fastClean = true;
      expect(t.push('Tu viens ce soir ?'), 'Non merci.');
      expect(t.takeReady(), 'Tu viens ce soir ?');
      expect(t.takeReady(), isNull);
      expect(t.push('Tu viens ce soir ?'), isNull);
    });
    test('sous-titre encore en train d\'apparaître : la suite est dite à part', () {
      final t = tracker();
      expect(t.push('Je ne'), 'Je ne');
      expect(t.push('Je ne sais pas quoi faire.'), 'sais pas quoi faire.');
      expect(t.push('Je ne sais pas quoi faire.'), isNull);
    });
    test('fin ajoutée à l\'image suivante : dite aussi', () {
      final t = tracker();
      expect(t.push('Je ne sais pas quoi faire ce'), 'Je ne sais pas quoi faire ce');
      expect(t.push('Je ne sais pas quoi faire ce soir'), 'soir');
      expect(t.lastWasFull, isFalse);
      expect(t.push('Je ne sais pas quoi faire ce soir'), isNull);
    });
    test('lecture nette', () {
      expect(ReadingVote.looksClean('Non, merci !', dict), isTrue);
      expect(ReadingVote.looksClean('Non, mrc1 !', dict), isFalse);
      expect(ReadingVote.looksClean('Non merci', dict, confidences: [0.9, 0.95]), isTrue);
      expect(ReadingVote.looksClean('Non merci', dict, confidences: [0.4, 0.5]), isFalse);
      expect(ReadingVote.looksClean('?!', dict), isFalse);
      expect(ReadingVote.looksClean('Non merci', null), isFalse);
    });
  });

  group('Seulement les sous-titres', () {
    final dict = WordList.fromWords([
      'non', 'merci', 'je', 'ne', 'sais', 'pas', 'quoi', 'faire', 'tu', 'viens', 'reste',
      'ok', 'ans', 'rendez', 'vous', 'à', 'ce', 'soir', 'on', 'part',
    ]);
    const zone = Rect.fromLTRB(0.15, 0.62, 0.85, 0.95);
    const sub = Rect.fromLTRB(0.3, 0.83, 0.7, 0.87); // centré, hauteur 0,04
    SeenGeom g(Rect r, String text, {double? angle}) => SeenGeom(r, text, angle: angle);
    StyleVerdict run(SubtitleStyle st, List<SeenGeom> lines, {int visible = 2, bool clean = false}) =>
        st.filter(lines, zone: zone, visibleLines: visible, dict: dict, needClean: clean);
    SubtitleStyle learnedStyle([DateTime Function()? clock, double? angle]) {
      final st = SubtitleStyle(clock: clock);
      for (final text in ['Non merci', 'Tu viens', 'Je ne sais pas']) {
        st.learn([g(sub, text, angle: angle)], dict: dict);
      }
      return st;
    }

    test('heure, chaîne, adresse web, mot-dièse : écartés', () {
      expect(isJunkLine('20:45', dict), isTrue);
      expect(isJunkLine('TF1', dict), isTrue);
      expect(isJunkLine('HD', dict), isTrue);
      expect(isJunkLine('www.france.tv', dict), isTrue);
      expect(isJunkLine('#Quotidien', dict), isTrue);
      expect(isJunkLine('Non.', dict), isFalse);
      expect(isJunkLine('OK', dict), isFalse);
      expect(isJunkLine('- 20 ans ?', dict), isFalse);
      expect(isJunkLine('Rendez-vous à 20h30.', dict), isFalse);
    });
    test('lignes réelles : les petits bouts du décor ne comptent pas', () {
      expect(isRealLine('Non merci', dict), isTrue);
      expect(isRealLine('ll', dict), isFalse);
      expect(isRealLine('20:45', dict), isFalse);
    });
    test('lignes l\'une sous l\'autre, ou ligne coupée en deux : un seul groupe', () {
      final groups = groupLines([
        sub,
        const Rect.fromLTRB(0.35, 0.88, 0.65, 0.92),
        const Rect.fromLTRB(0.16, 0.65, 0.3, 0.72),
      ]);
      expect(groups, [
        [0, 1],
        [2],
      ]);
      expect(groupLines([
        const Rect.fromLTRB(0.25, 0.83, 0.47, 0.87),
        const Rect.fromLTRB(0.53, 0.83, 0.75, 0.87),
      ]), [
        [0, 1],
      ]);
    });
    test('avant d\'apprendre : sous-titre lu, petit panneau sur le côté écarté', () {
      final v = run(SubtitleStyle(), [
        g(const Rect.fromLTRB(0.16, 0.65, 0.3, 0.72), 'HÔTEL'),
        g(sub, 'Non merci'),
      ]);
      expect(v.kept, {1});
      expect(v.ignored, {0});
      expect(v.reasons, {'pas centré'});
    });
    test('avant d\'apprendre : sous-titre un peu décalé, ou penché, lu quand même', () {
      expect(run(SubtitleStyle(), [g(const Rect.fromLTRB(0.4, 0.83, 0.62, 0.87), 'Non')]).kept, {0});
      expect(run(SubtitleStyle(), [g(sub, 'Non merci', angle: 90)]).kept, {0});
    });
    test('vraie phrase pas centrée : lue quand même', () {
      final v = run(SubtitleStyle(),
          [g(const Rect.fromLTRB(0.16, 0.8, 0.3, 0.84), 'Je ne sais pas quoi faire.')]);
      expect(v.kept, {0});
    });
    test('image pleine de texte (menu) : rien lu tant que rien n\'est appris', () {
      final v = run(SubtitleStyle(), [g(sub, 'Non merci')], visible: 12);
      expect(v.kept, isEmpty);
      expect(v.busy, isTrue);
      expect(v.reasons, {'menu ou page'});
      expect(run(SubtitleStyle(), [g(sub, 'Non merci')], visible: 9).kept, {0});
    });
    test('zone du haut : texte net exigé au début', () {
      expect(run(SubtitleStyle(), [g(sub, 'Xqzt brmw')], clean: true).kept, isEmpty);
      expect(run(SubtitleStyle(), [g(sub, 'Non merci')], clean: true).kept, {0});
    });
    test('appris : même taille et même place seulement', () {
      final st = learnedStyle();
      expect(st.learned, isTrue);
      expect(st.height, closeTo(0.04, 1e-9));
      expect(st.center, closeTo(0.5, 1e-9));
      // Deux fois plus grand (titre, enseigne) : écarté.
      final big = run(st, [g(const Rect.fromLTRB(0.3, 0.8, 0.7, 0.88), 'Non merci')]);
      expect(big.kept, isEmpty);
      expect(big.reasons, {'autre taille'});
      // Un peu plus grand ou plus petit (majuscules, accents) : lu.
      expect(run(st, [g(const Rect.fromLTRB(0.3, 0.83, 0.7, 0.88), 'Non merci')]).kept, {0});
      // Même taille mais à côté : écarté, sauf une vraie phrase.
      const off = Rect.fromLTRB(0.58, 0.83, 0.8, 0.87);
      expect(run(st, [g(off, 'POLICE')]).kept, isEmpty);
      expect(run(st, [g(off, 'Je ne sais pas quoi faire.')]).kept, {0});
      // Ligne coupée en deux par ML Kit : les deux morceaux sont lus.
      expect(
          run(st, [
            g(const Rect.fromLTRB(0.25, 0.83, 0.47, 0.87), 'Tu viens'),
            g(const Rect.fromLTRB(0.53, 0.83, 0.75, 0.87), 'ce soir'),
          ]).kept,
          {0, 1});
      // Menu à l'écran : le sous-titre qui a le bon aspect est lu, le reste non.
      expect(run(st, [g(sub, 'Non merci')], visible: 12).kept, {0});
      expect(run(st, [g(off, 'Je ne sais pas quoi faire.')], visible: 12).kept, isEmpty);
    });
    test('appris penché (téléphone pas droit) : l\'inclinaison compte à partir de là', () {
      final st = learnedStyle(null, 4);
      expect(run(st, [g(sub, 'On part', angle: 6)]).kept, {0});
      final v = run(st, [g(sub, 'On part', angle: 25)]);
      expect(v.kept, isEmpty);
      expect(v.reasons, {'penché'});
    });
    test('apprend seulement sur un sous-titre seul et assez lisible', () {
      final st = SubtitleStyle();
      st.learn([g(sub, 'Non merci'), g(const Rect.fromLTRB(0.16, 0.65, 0.3, 0.72), 'HÔTEL')],
          dict: dict);
      st.learn([g(sub, 'Xqzt brmw')], dict: dict);
      expect(st.samples, 0);
      st.learn([g(sub, 'Je ne sais pas qvoi')], dict: dict); // 4 mots sur 5
      expect(st.samples, 1);
    });
    test('téléphone déplacé : réapprend après 3 sous-titres du même aspect', () {
      var now = DateTime(2026, 11, 27, 18);
      final st = learnedStyle(() => now);
      const moved = Rect.fromLTRB(0.25, 0.78, 0.65, 0.87); // plus grand, décalé
      now = now.add(const Duration(seconds: 2));
      expect(run(st, [g(moved, 'Non merci')]).kept, isEmpty);
      now = now.add(const Duration(seconds: 2));
      expect(run(st, [g(moved, 'Tu viens')]).kept, isEmpty);
      now = now.add(const Duration(seconds: 2));
      expect(run(st, [g(moved, 'Je reste')]).kept, {0});
      expect(st.height, closeTo(0.09, 1e-9));
      now = now.add(const Duration(seconds: 2));
      expect(run(st, [g(moved, 'Non')]).kept, {0});
      expect(run(st, [g(sub, 'Non merci')]).kept, isEmpty);
    });
    test('bloqué 10 s sans rien lire : l\'aspect appris est oublié', () {
      var now = DateTime(2026, 11, 28, 10);
      final st = learnedStyle(() => now);
      const big = Rect.fromLTRB(0.3, 0.8, 0.7, 0.88);
      now = now.add(const Duration(seconds: 1));
      expect(run(st, [g(big, 'Xqzt')]).kept, isEmpty);
      now = now.add(const Duration(seconds: 5));
      expect(run(st, [g(big, 'Xqzt')]).kept, isEmpty);
      now = now.add(const Duration(seconds: 6));
      expect(run(st, [g(big, 'Xqzt')]).kept, {0});
      expect(st.learned, isFalse);
    });
  });

  group('Poignées du cadre', () {
    const bounds = Size(400, 225);
    test('cadre au milieu : barre au centre de sa zone tactile', () {
      expect(RoiOverlay.barOffset(const Rect.fromLTWH(50, 78, 300, 44), bounds, vertical: false),
          Offset.zero);
    });
    test('cadre jusqu\'en bas de l\'image : la barre reste sur le bord du cadre', () {
      // Bord du bas à 225 : zone tactile remontée à 181–225, barre à 215–225.
      final o = RoiOverlay.barOffset(const Rect.fromLTWH(50, 203, 300, 44), bounds, vertical: false);
      expect(o.dy, closeTo(17, 1e-9));
    });
    test('cadre tout en haut, ou contre le bord droit', () {
      expect(RoiOverlay.barOffset(const Rect.fromLTWH(50, -22, 300, 44), bounds, vertical: false).dy,
          closeTo(-17, 1e-9));
      expect(RoiOverlay.barOffset(const Rect.fromLTWH(378, 40, 44, 100), bounds, vertical: true).dx,
          closeTo(17, 1e-9));
    });
  });

  group('Tirets de dialogue', () {
    test('tiret mal lu par l\'OCR : répliques séparées quand même', () {
      expect(subtitleParts(['~ Tu viens ?', '_ Non.']), ['Tu viens ?', 'Non.']);
      expect(subtitleParts(['• Tu viens ?', '. Non.']), ['Tu viens ?', 'Non.']);
      expect(subtitleParts(['Tu viens ? -Non.']), ['Tu viens ?', 'Non.']);
      expect(subtitleParts(['...et puis rien.']), ['...et puis rien.']);
      expect(startsWithDash('~ Oui.'), isTrue);
      expect(startsWithDash('Oui.'), isFalse);
    });
    test('tiret perdu au vote : remis d\'après une lecture qui l\'a vu', () {
      expect(restoreParts('Tu viens ? Non, merci.', ['¦ Tu viens ? ¦ Non, merci.', 'Tu viens ? Non, merci.']),
          '¦ Tu viens ? ¦ Non, merci.');
      // Mot un peu différent à la coupure : coupé quand même.
      expect(restoreParts('Tu viens ? Nan, merci.', ['Tu viens ? ¦ Non, merci.']),
          'Tu viens ? ¦ Nan, merci.');
      // Aucune lecture n'a de tiret : rien ne change.
      expect(restoreParts('Tu viens ? Non.', ['Tu viens ? Non.']), 'Tu viens ? Non.');
      // Tiret vu une seule fois sur 6 lectures : ignoré.
      expect(restoreParts('Tu viens ? Non.', ['Tu viens ? ¦ Non.', for (var i = 0; i < 5; i++) 'Tu viens ? Non.']),
          'Tu viens ? Non.');
    });
  });

  group('Exposition automatique pour la télé', () {
    test('zone brûlée deux images de suite : on baisse de 0,5', () {
      var now = DateTime(2026, 12, 3, 19);
      final g = ExposureGuide(clock: () => now);
      double? next(double mean, double clipped, double current) =>
          g.next(mean: mean, clipped: clipped, current: current, min: -4, max: 4);
      expect(next(220, 0.5, 0), isNull); // une seule image : on attend
      expect(next(220, 0.5, 0), -0.5);
      // Pas plus d'un changement toutes les 1,5 s.
      now = now.add(const Duration(milliseconds: 500));
      expect(next(220, 0.5, -0.5), isNull);
      expect(next(220, 0.5, -0.5), isNull);
      now = now.add(const Duration(seconds: 2));
      expect(next(220, 0.5, -0.5), -1.0);
    });
    test('jamais en dessous de −3, ni au-dessus de 0 en remontant', () {
      var now = DateTime(2026, 12, 3, 19);
      final g = ExposureGuide(clock: () => now);
      g.next(mean: 230, clipped: 0.6, current: -3, min: -4, max: 4);
      expect(g.next(mean: 230, clipped: 0.6, current: -3, min: -4, max: 4), isNull);
      now = now.add(const Duration(seconds: 2));
      g.next(mean: 30, clipped: 0, current: -0.3, min: -4, max: 4);
      expect(g.next(mean: 30, clipped: 0, current: -0.3, min: -4, max: 4), 0.0);
    });
    test('bien exposé, ou sombre à 0 : rien ne change', () {
      final g = ExposureGuide();
      for (var i = 0; i < 4; i++) {
        expect(g.next(mean: 110, clipped: 0.05, current: 0, min: -4, max: 4), isNull);
        expect(g.next(mean: 30, clipped: 0, current: 0, min: -4, max: 4), isNull);
      }
      // Caméra sans réglage d'exposition.
      expect(g.next(mean: 230, clipped: 0.6, current: 0, min: 0, max: 0), isNull);
    });
  });

  group('Jeux vidéo : dialogues rapides', () {
    final dict = WordList.fromWords(['allez', 'on', 'bouge', 'y', 'va', 'je', 'ne', 'sais', 'pas', 'quoi']);

    test('noms des personnages comptés comme des mots', () {
      expect(ReadingVote.isLikelyName('Lucia'), isTrue);
      expect(ReadingVote.isLikelyName('Xqzt'), isFalse);
      expect(ReadingVote.looksClean('Allez Lucia, on bouge !', dict), isTrue);
      expect(ReadingVote.looksClean('Lucia Jason', dict), isFalse); // aucun vrai mot
      expect(ReadingVote.looksClean('LUCIA : Allez, on bouge !', dict), isTrue);
      expect(ReadingVote.withoutSpeakers('Jason: Quoi ?').trim(), 'Quoi ?');
    });
    test('sous-titre bref avec un nom : dit quand même', () {
      final t = SubtitleTracker()..dictionary = () => dict;
      expect(t.push('Allez Lucia, on bouge !'), isNull);
      expect(t.push('Je ne sais pas quoi.'), 'Allez Lucia, on bouge !');
      expect(t.missed, 0);
    });
    test('réplique redite après 3 s : dite de nouveau', () {
      var now = DateTime(2026, 12, 6, 20);
      final t = SubtitleTracker(stableFrames: 1)..clock = () => now;
      expect(t.push('Allez, on y va !'), 'Allez, on y va !');
      for (var i = 0; i < 3; i++) {
        t.push('');
      }
      now = now.add(const Duration(seconds: 4));
      expect(t.push('Allez, on y va !'), 'Allez, on y va !');
      // Revue tout de suite (reflet, image manquée) : pas redite.
      for (var i = 0; i < 3; i++) {
        t.push('');
      }
      now = now.add(const Duration(milliseconds: 800));
      expect(t.push('Allez, on y va !'), isNull);
    });
    test('sous-titre vu trop peu de temps : compté pour le diagnostic', () {
      final t = SubtitleTracker()..dictionary = () => dict;
      expect(t.push('Xqzt brmw vlop'), isNull);
      expect(t.push('Je ne sais pas quoi.'), isNull);
      expect(t.missed, 1);
      // Le début du sous-titre suivant (en train d'apparaître) ne compte pas.
      final u = SubtitleTracker()..dictionary = () => dict;
      u.push('Je ne');
      u.push('Je ne sais pas quoi.');
      expect(u.missed, 0);
    });
    test('image chargée (interface du jeu) : une vraie phrase au milieu reste lue', () {
      const zone = Rect.fromLTRB(0.15, 0.62, 0.85, 0.95);
      const sub = Rect.fromLTRB(0.3, 0.83, 0.7, 0.87);
      final st = SubtitleStyle();
      expect(st.filter([SeenGeom(sub, 'Je ne sais pas quoi.')], zone: zone, visibleLines: 12, dict: dict).kept, {0});
      expect(st.filter([SeenGeom(sub, 'Allez !')], zone: zone, visibleLines: 12, dict: dict).kept, isEmpty);
    });
  });

  group('Image figée', () {
    test('sous-titre resté à l\'écran : dit une seule fois, même après longtemps', () {
      var now = DateTime(2026, 12, 10, 19);
      final t = SubtitleTracker(stableFrames: 1)..clock = () => now;
      expect(t.push('Je ne sais pas quoi faire ce soir.'), 'Je ne sais pas quoi faire ce soir.');
      for (var i = 0; i < 40; i++) {
        now = now.add(const Duration(milliseconds: 800));
        // Lectures un peu différentes d'une image à l'autre, et une image
        // manquée de temps en temps.
        final reading = switch (i % 4) {
          0 => 'Je ne sais pas quoi faire ce soir.',
          1 => 'Je ne sais pas qvoi faire ce soir',
          2 => '',
          // Assez différente pour passer pour un autre sous-titre (similarité
          // 0,79) : avant, elle était redite.
          _ => 'Je sais pas quoi faire, ce soir non',
        };
        expect(t.push(reading), isNull, reason: 'image $i');
      }
    });
    test('après un vrai blanc, la même réplique est redite', () {
      var now = DateTime(2026, 12, 10, 19);
      final t = SubtitleTracker(stableFrames: 1)..clock = () => now;
      expect(t.push('Allez, on y va !'), 'Allez, on y va !');
      for (var i = 0; i < 4; i++) {
        t.push('');
      }
      now = now.add(const Duration(seconds: 4));
      expect(t.push('Allez, on y va !'), 'Allez, on y va !');
    });
    test('devenu « texte fixe » : reconnu comme le dernier sous-titre dit', () {
      final t = SubtitleTracker(stableFrames: 1);
      expect(t.isLastSaid('Bonjour.'), isFalse);
      t.push('Je ne sais pas quoi faire ce soir.');
      expect(t.isLastSaid('Je ne sais pas quoi faire ce soir'), isTrue);
      expect(t.isLastSaid('quoi faire ce soir'), isTrue);
      expect(t.isLastSaid('TF1'), isFalse);
    });
  });

  group('Phrases et mots écourtés', () {
    final dict = WordList.fromWords(
        ['je', 'ne', 'sais', 'pas', 'quoi', 'faire', 'ce', 'soir', 'on', 'va', 'au', 'garage', 'mes', 'amis', 'ami']);
    test('fin de phrase apparue plus tard : dite (avant, avalée comme « déjà dit »)', () {
      final t = SubtitleTracker(stableFrames: 1)..dictionary = () => dict;
      expect(t.push('Je ne sais pas quoi faire'), 'Je ne sais pas quoi faire');
      expect(t.push('Je ne sais pas quoi faire'), isNull);
      expect(t.push('Je ne sais pas quoi faire ce soir'), 'ce soir');
      expect(t.push('Je ne sais pas quoi faire ce soir'), isNull);
    });
    test('petite fin apparue plus tard : dite quand elle est revue', () {
      final t = SubtitleTracker(stableFrames: 1)..dictionary = () => dict;
      expect(t.push('Je ne sais pas quoi faire ce soir'), 'Je ne sais pas quoi faire ce soir');
      expect(t.push('Je ne sais pas quoi faire ce soir'), isNull);
      expect(t.push('Je ne sais pas quoi faire ce soir on'), isNull); // vue une fois
      expect(t.push('Je ne sais pas quoi faire ce soir on'), 'on');
      expect(t.push('Je ne sais pas quoi faire ce soir on'), isNull);
    });
    test('fin de phrase plus longue (autre lecture) : pas avalée comme « déjà dit »', () {
      final t = SubtitleTracker(stableFrames: 1)..dictionary = () => dict;
      expect(t.push('Je ne sais pas quoi faire'), 'Je ne sais pas quoi faire');
      t.push('Je ne sais pas quoi faire');
      t.push('Je ne sais pas quoi faire');
      // Nouvelle lecture assez différente (deux lignes) : seule la suite est dite.
      expect(t.push('Je ne sais pas quoi faire ce soir, on va au garage'), 'ce soir, on va au garage');
    });
    test('bout de bruit à la fin : pas dit', () {
      final t = SubtitleTracker(stableFrames: 1)..dictionary = () => dict;
      t.push('Je ne sais pas quoi faire');
      t.push('Je ne sais pas quoi faire');
      expect(t.push('Je ne sais pas quoi faire xqz'), isNull);
      expect(t.push('Je ne sais pas quoi faire xqz'), isNull);
    });
    test('fin de mot coupée sur une lecture : la forme longue l\'emporte', () {
      expect(
          ReadingVote.combine([const OcrReading('Salut mes ami'), const OcrReading('Salut mes amis')],
              dict: dict),
          'Salut mes amis');
      expect(
          ReadingVote.combine([const OcrReading('Salut mes amis'), const OcrReading('Salut mes ami')],
              dict: dict),
          'Salut mes amis');
    });
  });

  group('Niveau à bulle', () {
    test('téléphone droit : 0°, dans tous les sens', () {
      expect(rollDegrees(0, 9.8, DeviceOrientation.portraitUp), closeTo(0, 1e-9));
      expect(rollDegrees(9.8, 0, DeviceOrientation.landscapeLeft), closeTo(0, 1e-9));
      expect(rollDegrees(-9.8, 0, DeviceOrientation.landscapeRight), closeTo(0, 1e-9));
    });
    test('côté droit plus bas : négatif, « penché à droite »', () {
      // Portrait tourné de 5° dans le sens des aiguilles d'une montre.
      final a = 5 * 3.141592653589793 / 180;
      final roll = rollDegrees(-9.8 * math.sin(a), 9.8 * math.cos(a), DeviceOrientation.portraitUp);
      expect(roll, closeTo(-5, 1e-6));
      expect(levelText(roll), 'Penché à droite, 5 degrés');
      expect(levelText(0.6), 'Droit');
      expect(levelBand(0.8), 0);
      expect(levelBand(2), 1);
      expect(levelBand(-6), 2);
    });
    test('à plat : pas de niveau', () {
      expect(isFlat(0.3, 0.5, 9.7), isTrue);
      expect(isFlat(0.3, 9.5, 2), isFalse);
    });
    test('le filtre lisse les secousses', () {
      final f = LevelFilter();
      f.add(0, 9.8, 0);
      final r = f.add(5, 9.8, 0, alpha: 0.2);
      expect(r.x, closeTo(1, 1e-9));
    });
  });

  group('Phrases longues : la voix suit', () {
    test('long sous-titre : la voix accélère dès le début', () {
      final p = RatePacer();
      expect(p.next(0, ownChars: 40), 1.0); // court : vitesse choisie
      p.reset();
      expect(p.next(0, ownChars: 160), 1.15); // +15 % au plus (v1.1.031 ; +35 % avant)
      expect(p.next(0, ownChars: 300), 1.15);
    });
    test('rythme du film appris : vitesse qu\'il faut pour suivre', () {
      final m = PaceModel();
      expect(m.factor, 1.0); // rien d'appris
      final t0 = DateTime(2026, 12, 14, 10);
      // Sous-titres de 48 caractères toutes les 3 s : 16 caractères par seconde.
      for (var i = 0; i < 6; i++) {
        m.arrived(48, t0.add(Duration(seconds: 3 * i)));
      }
      expect(m.filmCps, closeTo(16, 0.01));
      // La voix dit 15 caractères par seconde à la vitesse choisie.
      m.spoken(60, const Duration(seconds: 4), 1.0);
      expect(m.voiceCps, closeTo(15, 0.01));
      expect(m.factor, closeTo(16 / 15 * 1.05, 0.001));
      // Jeu vidéo : dialogues bien plus rapides que la voix → 1,25 au plus
      // (v1.1.031, « voix trop rapide » ; 1,6 avant).
      final g = PaceModel();
      for (var i = 0; i < 6; i++) {
        g.arrived(90, t0.add(Duration(seconds: 3 * i)));
      }
      g.spoken(60, const Duration(seconds: 4), 1.0);
      expect(g.factor, PaceModel.maxFactor);
      // Phrase trop courte pour mesurer la voix (temps de démarrage du moteur).
      final c = PaceModel()..spoken(15, const Duration(seconds: 2), 1.0);
      expect(c.voiceCps, isNull);
      // Mesure faite en accéléré : ramenée à la vitesse choisie.
      final n = PaceModel()..spoken(60, const Duration(seconds: 2), 2.0);
      expect(n.voiceCps, closeTo(15, 0.01));
    });
    test('pause dans le dialogue : pas comptée dans le rythme', () {
      final m = PaceModel();
      final t0 = DateTime(2026, 12, 14, 10);
      m.arrived(60, t0);
      m.arrived(60, t0.add(const Duration(seconds: 30)));
      expect(m.filmCps, isNull);
    });
    test('le rythme du film sert de vitesse minimale', () {
      final p = RatePacer();
      expect(p.next(0, floor: 1.25), 1.25);
    });
    test('sans vrai retard, la voix ne dépasse pas +25 % (v1.1.031)', () {
      final p = RatePacer();
      expect(p.next(0, ownChars: 300, floor: 1.6), 1.25);
      expect(p.next(0, ownChars: 300, floor: 1.6), 1.25);
      // Vrai retard (sous-titres suivants en attente) : comme avant la v1.1.030.
      final q = RatePacer();
      expect(q.next(300), 1.3);
      expect(q.next(300), 1.6);
      expect(q.next(300), 1.8);
    });
  });

  group('Bips de cadrage', () {
    test('rien dans la zone : pas de bip', () {
      expect(aimBeepHz(0, 1), isNull);
    });
    test('plus aigu quand le texte est lisible', () {
      expect(aimBeepHz(1, readabilityFromConfidence([0.3, 0.35])), 440);
      expect(aimBeepHz(2, readabilityFromConfidence([0.97, 0.99])), 1320);
      final mid = aimBeepHz(1, readabilityFromConfidence([0.7]))!;
      expect(mid, greaterThan(440));
      expect(mid, lessThan(1320));
      expect(readabilityFromConfidence(const []), 0.5);
    });
  });
  group('Profils de zone', () {
    const salon = ZoneProfile(
        name: 'Télé du salon', top: 0.6, bottom: 0.9, left: 0.1, right: 0.9, zoom: 2, exposure: -1);
    const bureau = ZoneProfile(
        name: 'Ordinateur', top: 0.7, bottom: 0.95, left: 0.2, right: 0.8, zoom: 1, exposure: 0);

    test('enregistrés puis relus', () {
      final back = decodeProfiles(encodeProfiles([salon, bureau]));
      expect(back.map((p) => p.name), ['Télé du salon', 'Ordinateur']);
      expect(back.first.zoom, 2);
      expect(back.first.exposure, -1);
    });
    test('même nom : remplacé ; supprimé par son nom', () {
      final changed = ZoneProfile(
          name: 'télé du salon', top: 0.5, bottom: 0.8, left: 0.1, right: 0.9, zoom: 1, exposure: 0);
      final list = upsertProfile([salon, bureau], changed);
      expect(list.length, 2);
      expect(list.first.top, 0.5);
      expect(removeProfile(list, 'ORDINATEUR').map((p) => p.name), ['télé du salon']);
    });
    test('8 profils au plus', () {
      var list = <ZoneProfile>[];
      for (var i = 0; i < 10; i++) {
        list = upsertProfile(list, ZoneProfile(
            name: 'P$i', top: 0.6, bottom: 0.9, left: 0.1, right: 0.9, zoom: 1, exposure: 0));
      }
      expect(list.length, ZoneProfile.max);
      expect(list.first.name, 'P2');
    });
    test('profil en cours reconnu', () {
      expect(salon.matches(top: 0.601, bottom: 0.9, left: 0.1, right: 0.9, zoom: 2, exposure: -1), isTrue);
      expect(salon.matches(top: 0.7, bottom: 0.9, left: 0.1, right: 0.9, zoom: 2, exposure: -1), isFalse);
    });
    test('données abîmées : liste vide', () {
      expect(decodeProfiles('pas du json'), isEmpty);
      expect(decodeProfiles('[{"top": 0.5}]'), isEmpty);
    });
  });
  group('Mots épelés lettre par lettre (retour du 26/11/2026)', () {
    test('mot en majuscules dans une phrase normale', () {
      expect(speakableText('Il a dit NON !'), 'Il a dit Non !');
      expect(speakableText('Je VEUX partir.'), 'Je Veux partir.');
      expect(speakableText('Bienvenue à PARIS.'), 'Bienvenue à Paris.');
    });
    test('réplique courte en majuscules', () {
      expect(speakableText('OUI.'), 'Oui.');
      expect(speakableText('- TU ? - MOI.'), '- Tu ? - Moi.');
    });
    test('majuscule mal lue au milieu d\'un mot', () {
      expect(speakableText('Tu vIens ?'), 'Tu viens ?');
      expect(speakableText('SHte plaît'), 'Shte plaît');
    });
    test('lettres espacées', () {
      expect(speakableText('N O N, merci.'), 'Non, merci.');
    });
    test('sigles, chiffres romains et codes gardés', () {
      expect(speakableText('Le FBI arrive.'), 'Le FBI arrive.');
      expect(speakableText('Louis XIV est là.'), 'Louis XIV est là.');
      expect(speakableText('Appelle le MI6.'), 'Appelle le MI6.');
      expect(speakableText('On regarde la TV.'), 'On regarde la TV.');
    });
  });
  test('scène rapide : 6 sous-titres de 60 caractères en attente, aucun abandonné', () {
    expect(
      SpeechService.toDrop([for (var b = 1; b <= 6; b++) (batch: b, weight: 60)],
          SpeechService.maxWaitingChars),
      0,
    );
  });

  group('Apprentissage des mots (28/11/2026)', () {
    WordList dict() => WordList.fromWords([
          'je', 'tu', 'viens', 'où', 'es', 'merci', 'de', 'la', 'maison', 'rentre', 'elle',
          'est', 'va', 'ne', 'sais', 'sait', 'pas', 'non', 'on', 'il', 'regarde', 'en',
          'oui', 'nous', 'vous', 'à',
        ]);
    OcrReading r(String t, [Map<String, double> c = const {}]) => OcrReading(t, confidence: c);

    test('un nom lu sans hésiter dans 3 sous-titres est appris', () {
      final d = dict();
      final l = WordLearner();
      expect(l.observe('fr', 'Arya, viens !', dict: d, readings: [r('Arya, viens !'), r('Arya, viens !')]),
          isEmpty);
      expect(l.observe('fr', 'Où es-tu, Arya ?', dict: d, readings: [r('Où es-tu, Arya ?'), r('Où es-tu, Arya ?')]),
          isEmpty);
      expect(d.contains('arya'), isFalse);
      expect(l.observe('fr', 'Merci Arya.', dict: d, readings: [r('Merci Arya.'), r('Merci Arya.')]),
          ['arya']);
      expect(d.contains('arya'), isTrue);
      expect(ReadingVote.isKnownWord('Arya', d), isTrue);
      expect(ReadingVote.looksClean('Merci Arya.', d), isTrue);
      expect(l.wordsOf('fr'), ['arya']);
    });

    test('le même sous-titre redit ne compte qu\'une fois', () {
      final d = dict();
      final l = WordLearner();
      for (var i = 0; i < 5; i++) {
        l.observe('fr', 'Merci Arya.', dict: d, readings: [r('Merci Arya.'), r('Merci Arya.')]);
      }
      expect(d.contains('arya'), isFalse);
    });

    test('lectures en désaccord ou ML Kit peu sûr : rien n\'est appris', () {
      final d = dict();
      final l = WordLearner();
      l.observe('fr', 'Merci Arya.', dict: d, readings: [r('Merci Arya.'), r('Merci Arva.')]);
      l.observe('fr', 'Viens Arya.', dict: d, readings: [r('Viens Arya.', {'arya': 0.5})]);
      l.observe('fr', 'Non Arya.', dict: d, readings: [r('Non Arya.'), r('Non Arva.')]);
      l.observe('fr', 'Oui Arya.', dict: d, readings: [r('Oui Arya.'), r('Oui Arva.')]);
      expect(d.contains('arya'), isFalse);
      // Lecture unique, ML Kit sûr de lui : compte entièrement.
      l.observe('fr', 'Va Arya.', dict: d, readings: [r('Va Arya.', {'arya': 0.95})]);
      l.observe('fr', 'Tu es Arya.', dict: d, readings: [r('Tu es Arya.', {'arya': 0.9})]);
      l.observe('fr', 'Elle est Arya.', dict: d, readings: [r('Elle est Arya.', {'arya': 0.92})]);
      expect(d.contains('arya'), isTrue);
    });

    test('sigles et sous-titres pleins de mots inconnus ne sont pas appris', () {
      final d = dict();
      final l = WordLearner();
      for (final t in ['Regarde la HD', 'Regarde en HD', 'Regarde HD']) {
        l.observe('fr', t, dict: d, readings: [r(t), r(t)]);
      }
      for (final t in ['Xqoz brul tank vex', 'Xqoz brul tank vix', 'Xqoz brul tank vox']) {
        l.observe('fr', t, dict: d, readings: [r(t), r(t)]);
      }
      expect(l.wordCount(), 0);
    });

    test('erreur de lecture vue 2 fois : corrigée directement', () {
      final d = dict();
      final l = WordLearner();
      l.observe('fr', 'Je rentre à la maison.',
          dict: d, readings: [r('Je rentre à la rnaison.'), r('Je rentre à la maison.')]);
      expect(l.applyFixes('fr', 'Va à la rnaison.', dict: d), 'Va à la rnaison.');
      l.observe('fr', 'Elle est à la maison.',
          dict: d, readings: [r('Elle est à la maison.'), r('Elle est à la rnaison.')]);
      expect(l.fixCountOf('fr'), 1);
      expect(l.applyFixes('fr', 'Va à la rnaison.', dict: d), 'Va à la maison.');
      expect(l.applyFixes('fr', 'Rnaison !', dict: d), 'Maison !');
      expect(l.applyFixes('de', 'rnaison', dict: d), 'rnaison');
    });

    test('un nom appris : la correction y ramène les lectures abîmées', () {
      final d = dict();
      final l = WordLearner();
      for (final t in ['Hermione, viens.', 'Merci Hermione.', 'Non, Hermione.']) {
        l.observe('fr', t, dict: d, readings: [r(t), r(t)]);
      }
      expect(d.contains('hermione'), isTrue);
      expect(SpellFixer.fix('Hermione, viens.', d, lang: 'fr'), 'Hermione, viens.');
      // À confirmer : la correction n'y ramène encore rien.
      expect(l.isConfirmed('fr', 'hermione'), isFalse);
      expect(SpellFixer.fix('Herrnione, viens.', d, lang: 'fr'), 'Herrnione, viens.');
      for (final t in ['Oui, Hermione.', 'Va, Hermione.', 'Tu es Hermione.']) {
        l.observe('fr', t, dict: d, readings: [r(t), r(t)]);
      }
      expect(l.isConfirmed('fr', 'hermione'), isTrue);
      expect(l.provisionalCount('fr'), 0);
      expect(SpellFixer.fix('Herrnione, viens.', d, lang: 'fr'), 'Hermione, viens.');
    });

    test('suites de mots apprises : départagent deux vrais mots', () {
      final d = dict();
      final l = WordLearner();
      final readings = [r('je ne sait pas'), r('je ne sais pas')];
      expect(ReadingVote.combine(readings, dict: d), 'je ne sait pas');
      for (final t in ['Je ne sais pas.', 'Non, je ne sais pas.', 'Oui, je ne sais pas.', 'Tu ne sais pas.']) {
        l.observe('fr', t, dict: d, readings: [r(t), r(t)]);
      }
      final ctx = l.contextFor('fr')!;
      expect(ctx.follows('ne', 'sais'), 1.0);
      expect(ctx.follows('ne', 'sait'), 0.0);
      expect(ReadingVote.combine(readings, dict: d, context: ctx), 'je ne sais pas');
      // Pas de suite entre deux phrases.
      expect(ctx.follows('pas', 'non'), 0.0);
    });

    test('mémorisé, relu, désactivé, oublié', () {
      final d = dict();
      final l = WordLearner();
      for (final t in ['Arya, viens !', 'Merci Arya.', 'Non, Arya.']) {
        l.observe('fr', t, dict: d, readings: [r(t), r(t)]);
      }
      final again = WordLearner.fromJson(l.toJson());
      final d2 = dict();
      again.bind('fr', d2);
      expect(d2.contains('arya'), isTrue);
      again.enabled = false;
      expect(d2.contains('arya'), isFalse);
      expect(again.observe('fr', 'Merci Hermione.', dict: d2), isEmpty);
      again.enabled = true;
      expect(d2.contains('arya'), isTrue);
      again.forget('fr', 'arya');
      expect(d2.contains('arya'), isFalse);
      expect(again.wordCount(), 0);
      expect(WordLearner.fromJson('pas du json').wordCount(), 0);
      l.clear();
      expect(d.contains('arya'), isFalse);
      expect(l.wordCount(), 0);
    });

    test('le suivi garde les lectures du sous-titre dit', () {
      final t = SubtitleTracker(stableFrames: 2);
      expect(t.push('Merci Arya.'), isNull);
      expect(t.push('Merci Arya.'), isNotNull);
      expect(t.lastReadings.length, 2);
    });
  });

  group('Ponctuation', () {
    final fr = WordList.fromWords([
      'viens', 'arrête', 'pourquoi', 'quoi', 'que', 'quel', 'tu', 'hôte', 'hôtel', 'miche',
      'bon', 'alors', 'on', 'y', 'va', 'oui', 'mais', 'non', 'vite', 'as', 'vu', 'il', 'en', 'a', 'sur',
      'saison', 'chapitre', 'se', 'voit', 'vers',
    ]);
    final es = WordList.fromWords(['qué', 'haces', 'vienes', 'no', 'me', 'digas', 'quieres', 'venir', 'nuevo']);
    final en = WordList.fromWords(['stop', 'really', 'here', 'go']);
    test('« ! » lu comme un l, un 1 ou un I', () {
      expect(fixPunctuation('Viensl', lang: 'fr', dict: fr), 'Viens!');
      expect(fixPunctuation('Viens1 Vite!', lang: 'fr', dict: fr), 'Viens! Vite!');
      expect(fixPunctuation('Arrêtel', lang: 'fr', dict: fr), 'Arrête!');
      expect(fixPunctuation('Stopl', lang: 'en', dict: en), 'Stop!');
    });
    test('vrais mots et noms propres gardés', () {
      expect(fixPunctuation('Quel', lang: 'fr', dict: fr), 'Quel');
      expect(fixPunctuation('Hôtel', lang: 'fr', dict: fr), 'Hôtel');
      expect(fixPunctuation('Tu as vu Michel', lang: 'fr', dict: fr), 'Tu as vu Michel');
      expect(fixPunctuation('Viensl', lang: 'fr'), 'Viensl'); // sans dictionnaire : on ne devine pas
    });
    test('« ? » lu comme un 7', () {
      expect(fixPunctuation('Pourquoi7', lang: 'fr', dict: fr), 'Pourquoi?');
      expect(fixPunctuation('Tu viens 7', lang: 'fr', dict: fr), 'Tu viens ?');
      expect(fixPunctuation('Il en a 3 sur 7', lang: 'fr', dict: fr), 'Il en a 3 sur 7');
      expect(fixPunctuation('Saison 7', lang: 'fr', dict: fr), 'Saison 7');
      expect(fixPunctuation('Chapitre 7', lang: 'fr', dict: fr), 'Chapitre 7');
      expect(fixPunctuation('On se voit vers 7', lang: 'fr', dict: fr), 'On se voit vers 7');
      expect(fixPunctuation('Really7', lang: 'en', dict: en), 'Really?');
    });
    test('apostrophes et élisions', () {
      expect(fixPunctuation("j' ai vu l` homme", lang: 'fr'), "j'ai vu l'homme");
      expect(fixPunctuation("I' m here, don' t go", lang: 'en'), "I'm here, don't go");
    });
    test('espaces et signes en double', () {
      expect(fixPunctuation('Oui,mais non.Tu viens?Non', lang: 'fr'), 'Oui, mais non. Tu viens? Non');
      expect(fixPunctuation('oui , mais demain .', lang: 'fr'), 'oui, mais demain.');
      expect(fixPunctuation('Oui,.', lang: 'fr'), 'Oui.');
      expect(fixPunctuation('Non ?.', lang: 'fr'), 'Non ?');
      expect(fixPunctuation('3,5 euros', lang: 'fr'), '3,5 euros');
      expect(fixPunctuation('U.S.A. et M.Dupont', lang: 'fr'), 'U.S.A. et M.Dupont');
      expect(fixPunctuation('Je sais... oui', lang: 'fr'), 'Je sais... oui');
    });
    test('point suivi d\'une minuscule : virgule', () {
      expect(fixPunctuation('Bon. alors on y va', lang: 'fr', dict: fr), 'Bon, alors on y va');
      expect(fixPunctuation('etc. et', lang: 'fr'), 'etc. et');
    });
    test('espagnol : « ¿ » et « ¡ »', () {
      expect(fixPunctuation('iQué haces?', lang: 'es', dict: es), '¿Qué haces?');
      expect(fixPunctuation('jNo me digas!', lang: 'es', dict: es), '¡No me digas!');
      expect(fixPunctuation('¿Vienes', lang: 'es', dict: es), '¿Vienes?');
      expect(fixPunctuation('¿Vienes.', lang: 'es', dict: es), '¿Vienes?');
      expect(fixPunctuation('¿Vienes...', lang: 'es', dict: es), '¿Vienes...');
      expect(fixPunctuation('¿Sr. García?', lang: 'es', dict: es), '¿Sr. García?');
      expect(fixPunctuation('¿Quieres venir,', lang: 'es', dict: es), '¿Quieres venir,');
      expect(fixPunctuation('iPhone nuevo', lang: 'es', dict: es), 'iPhone nuevo');
      expect(fixPunctuation('¿Me llamas a las 3.30?', lang: 'es', dict: es), '¿Me llamas a las 3.30?');
      expect(fixPunctuation('¿Me llamas a las 3.30', lang: 'es', dict: es), '¿Me llamas a las 3.30?');
      expect(fixPunctuation('¿Qué hora es? Son las 3.', lang: 'es', dict: es), '¿Qué hora es? Son las 3.');
      expect(fixPunctuation('¿Vas a ver a la Dra. López?', lang: 'es', dict: es), '¿Vas a ver a la Dra. López?');
    });
    test('vote : un « ? » perdu par deux lectures sur trois reste', () {
      final dict = WordList.fromWords(['tu', 'viens', 'ce', 'soir']);
      expect(
        ReadingVote.combine([
          const OcrReading('Tu viens ce soir'),
          const OcrReading('Tu viens ce soir ?'),
          const OcrReading('Tu viens ce soir'),
        ], dict: dict),
        'Tu viens ce soir ?',
      );
      expect(
        ReadingVote.combine([
          const OcrReading('Tu viens, ce soir?'),
          const OcrReading('Tu viens ce soir.'),
          const OcrReading('Tu viens, ce soir?'),
        ], dict: dict),
        'Tu viens, ce soir?',
      );
    });
    test('vote : la ponctuation ne compte pas comme un mot', () {
      final dict = WordList.fromWords(['qué', 'haces']);
      expect(
        ReadingVote.combine([
          const OcrReading('¿ Qué haces ?'),
          const OcrReading('Qué haces'),
        ], dict: dict),
        '¿ Qué haces ?',
      );
    });
    test('voix : signe en tête retiré, tiret de fin en suspension', () {
      expect(speakableText(', et puis on part'), 'et puis on part');
      expect(speakableText('Je pense que -'), 'Je pense que…');
    });
  });

  group('Apprentissage des mots plus robuste (28/11/2026)', () {
    WordList dict([List<String> more = const []]) => WordList.fromWords([
          'je', 'tu', 'il', 'elle', 'on', 'nous', 'vois', 'merci', 'viens', 'non', 'oui', 'la',
          'maison', 'aria', 'va', 'es', ...more,
        ]);
    OcrReading r(String t, {int frame = -1, Map<String, double> c = const {}}) =>
        OcrReading(t, confidence: c, frame: frame);

    test('lecture normale et renforcée d\'une même image : pas deux preuves', () {
      final d = dict();
      final l = WordLearner();
      var f = 0;
      for (final t in ['Merci Zorvan.', 'Viens Zorvan.', 'Non Zorvan.']) {
        f++;
        l.observe('fr', t, dict: d, readings: [r(t, frame: f), r(t, frame: f)]);
      }
      expect(d.contains('zorvan'), isFalse); // 3 × 0,75
      l.observe('fr', 'Oui Zorvan.', dict: d, readings: [r('Oui Zorvan.', frame: 9), r('Oui Zorvan.', frame: 9)]);
      expect(d.contains('zorvan'), isTrue);
    });

    test('mot ordinaire : 4 preuves ; mot qui ressemble à un mot connu : 6', () {
      final d = dict([for (var i = 0; i < 6000; i++) 'mot$i', 'marmotte']);
      final l = WordLearner();
      final who = ['je', 'tu', 'il', 'elle', 'on', 'nous'];
      for (var i = 0; i < 3; i++) {
        final t = '${who[i]} vois zorglub';
        l.observe('fr', t, dict: d, readings: [r(t), r(t)]);
      }
      expect(d.contains('zorglub'), isFalse);
      l.observe('fr', 'nous vois zorglub', dict: d, readings: [r('nous vois zorglub'), r('nous vois zorglub')]);
      expect(d.contains('zorglub'), isTrue);

      expect(SpellFixer.fix('rnarmotte', d), 'marmotte');
      for (var i = 0; i < 5; i++) {
        final t = '${who[i]} vois la rnarmotte';
        l.observe('fr', t, dict: d, readings: [r(t), r(t)]);
      }
      expect(d.contains('rnarmotte'), isFalse);
      l.observe('fr', 'nous vois la rnarmotte',
          dict: d, readings: [r('nous vois la rnarmotte'), r('nous vois la rnarmotte')]);
      expect(d.contains('rnarmotte'), isTrue);
    });

    test('mot appris contredit par les lectures : oublié et plus jamais appris', () {
      final d = dict();
      final l = WordLearner();
      for (final t in ['Merci Arya.', 'Viens Arya.', 'Non Arya.']) {
        l.observe('fr', t, dict: d, readings: [r(t), r(t)]);
      }
      expect(d.contains('arya'), isTrue);
      // Une autre lecture donne « Aria », mot du dictionnaire, à sa place.
      l.observe('fr', 'Oui Arya.', dict: d, readings: [r('Oui Arya.'), r('Oui Aria.')]);
      expect(d.contains('arya'), isTrue);
      l.observe('fr', 'Va Arya.', dict: d, readings: [r('Va Arya.'), r('Va Aria.')]);
      expect(d.contains('arya'), isFalse);
      expect(l.isBlocked('fr', 'arya'), isTrue);
      for (final t in ['Tu es Arya.', 'Elle Arya.', 'On Arya.', 'Nous Arya.']) {
        l.observe('fr', t, dict: d, readings: [r(t), r(t)]);
      }
      expect(d.contains('arya'), isFalse);
    });

    test('mot appris écarté par le vote au profit d\'un mot du dictionnaire : contredit', () {
      final d = dict();
      final l = WordLearner();
      for (final t in ['Merci Arya.', 'Viens Arya.', 'Non Arya.']) {
        l.observe('fr', t, dict: d, readings: [r(t), r(t)]);
      }
      l.observe('fr', 'Oui aria.', dict: d, readings: [r('Oui Arya.'), r('Oui aria.')]);
      l.observe('fr', 'Va aria.', dict: d, readings: [r('Va Arya.'), r('Va aria.')]);
      expect(d.contains('arya'), isFalse);
    });

    test('mot oublié à la main : plus jamais appris', () {
      final d = dict();
      final l = WordLearner();
      for (final t in ['Merci Arya.', 'Viens Arya.', 'Non Arya.']) {
        l.observe('fr', t, dict: d, readings: [r(t), r(t)]);
      }
      l.forget('fr', 'arya');
      for (final t in ['Oui Arya.', 'Va Arya.', 'Tu es Arya.', 'Elle Arya.']) {
        l.observe('fr', t, dict: d, readings: [r(t), r(t)]);
      }
      expect(d.contains('arya'), isFalse);
      l.clear();
      expect(l.isBlocked('fr', 'arya'), isFalse);
    });

    test('erreur apprise : retirée si le mot est lu sans hésiter, prudente sur les noms', () {
      final d = dict();
      final l = WordLearner();
      for (final t in ['je vois la maison', 'tu vois la maison', 'il vois la maison', 'on vois la maison']) {
        l.observe('fr', t, dict: d, readings: [r(t.replaceFirst('maison', 'rnaison')), r(t)]);
      }
      expect(l.applyFixes('fr', 'la rnaison', dict: d), 'la maison');
      expect(l.applyFixes('fr', 'Rnaison !', dict: d), 'Maison !'); // début de phrase
      expect(l.applyFixes('fr', 'je vois Rnaison', dict: d), 'je vois Maison'); // vu 4 fois

      final l2 = WordLearner();
      for (final t in ['je vois la maison', 'tu vois la maison']) {
        l2.observe('fr', t, dict: d, readings: [r(t.replaceFirst('maison', 'rnaison')), r(t)]);
      }
      expect(l2.applyFixes('fr', 'je vois Rnaison', dict: d), 'je vois Rnaison'); // nom ?
      expect(l2.applyFixes('fr', 'la rnaison', dict: d), 'la maison');
      // « rnaison » lu ensuite sans hésiter par toutes les lectures : l'erreur perd une voix.
      l2.observe('fr', 'elle vois la rnaison',
          dict: d, readings: [r('elle vois la rnaison'), r('elle vois la rnaison')]);
      expect(l2.applyFixes('fr', 'la rnaison', dict: d), 'la rnaison');
    });

    test('au plus 15 nouveaux mots en 10 minutes', () {
      final d = dict();
      final l = WordLearner();
      final names = [
        'Alaric', 'Brunor', 'Cyrella', 'Dorvan', 'Elkine', 'Faramon', 'Gwenor', 'Halvir',
        'Iselde', 'Joranne', 'Kelmor', 'Lysandre', 'Morvane', 'Nerith', 'Orsolya', 'Pelmira',
      ];
      final t0 = DateTime(2026, 11, 28, 20);
      for (final n in names) {
        for (final w in ['Merci', 'Viens', 'Non']) {
          l.observe('fr', '$w $n.', dict: d, readings: [r('$w $n.'), r('$w $n.')], now: t0);
        }
      }
      expect(l.wordCount('fr'), 15);
      expect(d.contains('pelmira'), isFalse);
      l.observe('fr', 'Oui Pelmira.',
          dict: d, readings: [r('Oui Pelmira.'), r('Oui Pelmira.')], now: t0.add(const Duration(minutes: 11)));
      expect(d.contains('pelmira'), isTrue);
    });

    test('mémoire : ancienne version relue, langue abîmée ignorée seule', () {
      final old = WordLearner.fromJson(
          '{"v":1,"langs":{"fr":{"words":{"arya":[2,300]},"cands":{"zorglub":[1.5,300]},"fixes":{},"pairs":{}}}}');
      final d = dict();
      old.bind('fr', d);
      expect(d.contains('arya'), isTrue);
      expect(old.isConfirmed('fr', 'arya'), isTrue);
      expect(d.rank['arya'], WordList.learnedRank);

      final mixed = WordLearner.fromJson('{"v":2,"langs":{"fr":{"words":{"arya":[1,1,0]}},"de":{"words":"x"}}}');
      expect(mixed.wordCount('fr'), 1);
      expect(mixed.wordCount('de'), 0);
      expect(mixed.isConfirmed('fr', 'arya'), isFalse);
      final back = WordLearner.fromJson(mixed.toJson());
      expect(back.wordCount('fr'), 1);
    });

    test('le suivi numérote les images des lectures', () {
      final t = SubtitleTracker(stableFrames: 2);
      t.push('Merci Arya.', alternatives: const [OcrReading('Merci Arya.')]);
      t.push('Merci Arya.');
      final frames = {for (final x in t.lastReadings) x.frame};
      expect(t.lastReadings.length, 3);
      expect(frames.length, 2);
      expect(frames.contains(-1), isFalse);
    });
  });

  group('Partage des mots appris (29/11/2026)', () {
    WordList dict() => WordList.fromWords([
          'je', 'tu', 'il', 'elle', 'on', 'nous', 'vois', 'merci', 'viens', 'non', 'oui', 'la',
          'maison', 'aria', 'va', 'es', 'rentre', 'est',
        ]);
    OcrReading r(String t) => OcrReading(t);

    /// Apprend « arya » (confirmé), « zorvan » (à confirmer), l'erreur
    /// « rnaison » -> « maison », et rejette « carnion ».
    WordLearner trained(WordList d) {
      final l = WordLearner();
      for (final t in ['Merci Arya.', 'Viens Arya.', 'Non Arya.', 'Oui Arya.', 'Va Arya.', 'Tu es Arya.']) {
        l.observe('fr', t, dict: d, readings: [r(t), r(t)]);
      }
      for (final t in ['Merci Zorvan.', 'Viens Zorvan.', 'Non Zorvan.']) {
        l.observe('fr', t, dict: d, readings: [r(t), r(t)]);
      }
      for (final t in ['je rentre à la maison', 'elle est à la maison']) {
        l.observe('fr', t, dict: d, readings: [r(t.replaceFirst('maison', 'rnaison')), r(t)]);
      }
      for (final t in ['Merci Carnion.', 'Viens Carnion.', 'Non Carnion.']) {
        l.observe('fr', t, dict: d, readings: [r(t), r(t)]);
      }
      l.forget('fr', 'carnion');
      return l;
    }

    test('export : mots confirmés, erreurs actives, mots rejetés ; jamais les suites', () {
      final d = dict();
      final l = trained(d);
      expect(l.isConfirmed('fr', 'arya'), isTrue);
      final pack = l.toPack(source: 'a1b2c3d4e5f60718', app: '1.0.110', now: DateTime(2026, 11, 29));
      final fr = pack.langs['fr']!;
      expect(fr.words.keys, ['arya']); // pas « zorvan », encore à confirmer
      expect(fr.fixes['rnaison']?.$1, 'maison');
      expect(fr.rejected, contains('carnion'));
      expect(pack.created, '2026-11-29');
      final json = pack.encode();
      expect(json.contains('|'), isFalse); // aucune suite de mots
      expect(json.contains('merci'), isFalse);
    });

    test('fichier relu à l\'identique ; fichiers étrangers ou trop récents refusés', () {
      final pack = trained(dict()).toPack(source: 'a1b2c3d4e5f60718');
      final back = WordPack.parse(pack.encode());
      expect(back.source, 'a1b2c3d4e5f60718');
      expect(back.langs['fr']!.words, pack.langs['fr']!.words);
      expect(back.langs['fr']!.fixes['rnaison'], pack.langs['fr']!.fixes['rnaison']);
      expect(() => WordPack.parse('pas du json'), throwsFormatException);
      expect(() => WordPack.parse('{"format":"autre","version":1}'), throwsFormatException);
      expect(() => WordPack.parse('{"format":"voxliso-words","version":99}'), throwsFormatException);
      // Mots mal formés ignorés, champs inconnus acceptés.
      final p = WordPack.parse('{"format":"voxliso-words","version":1,"nouveau":true,'
          '"langs":{"fr":{"words":{"arya":3,"HD":2,"x1y":1,"ok":1,"élodie":2},'
          '"fixes":{"rnaison":["maison",2],"abc":["abc",2]}},"??":{"words":{"mot":1}}}}');
      expect(p.langs.keys, ['fr']);
      expect(p.langs['fr']!.words.keys, ['arya', 'élodie']);
      expect(p.langs['fr']!.fixes.keys, ['rnaison']);
      expect(p.source, '');
    });

    test('import : mots à confirmer, mots bloqués ou connus laissés, erreurs actives', () {
      final pack = trained(dict()).toPack(source: 'a1b2c3d4e5f60718');
      final d2 = dict();
      final other = WordLearner()..bind('fr', d2);
      final res = other.importPack(pack);
      expect(res.words, 1);
      expect(res.fixes, 1);
      expect(d2.contains('arya'), isTrue);
      expect(other.isConfirmed('fr', 'arya'), isFalse); // à confirmer ici
      expect(other.applyFixes('fr', 'la rnaison', dict: d2), 'la maison');
      expect(d2.contains('carnion'), isFalse); // les rejets ne servent qu'aux fusions
      // Deuxième import : rien de nouveau.
      expect(other.importPack(pack).words, 0);
      // Un mot oublié ici n'est pas réimporté.
      other.forget('fr', 'arya');
      expect(other.importPack(pack).words, 0);
      expect(d2.contains('arya'), isFalse);
      // Mot déjà dans le dictionnaire : laissé.
      final p = WordPack.parse('{"format":"voxliso-words","version":1,'
          '"langs":{"fr":{"words":{"maison":5,"daenor":4}}}}');
      final res2 = other.importPack(p);
      expect(res2.words, 1);
      expect(d2.learned.contains('maison'), isFalse);
      // Apprentissage coupé : rien n'est importé.
      final off = WordLearner()..enabled = false;
      expect(off.importPack(pack).words, 0);
    });

    test('un mot importé contredit ici est oublié comme les autres', () {
      final d2 = dict();
      final other = WordLearner()..bind('fr', d2);
      other.importPack(WordPack.parse('{"format":"voxliso-words","version":1,'
          '"langs":{"fr":{"words":{"arya":5}}}}'));
      other.observe('fr', 'Oui Arya.', dict: d2, readings: [r('Oui Arya.'), r('Oui Aria.')]);
      other.observe('fr', 'Va Arya.', dict: d2, readings: [r('Va Arya.'), r('Va Aria.')]);
      expect(d2.contains('arya'), isFalse);
      expect(other.isBlocked('fr', 'arya'), isTrue);
    });

    test('fusion : au moins 2 téléphones différents, rejets et désaccords pris en compte', () {
      WordPack pack(String source, Map<String, int> words,
          {Map<String, (String, int)> fixes = const {}, List<String> rejected = const []}) {
        final l = LangPack();
        l.words.addAll(words);
        l.fixes.addAll(fixes);
        l.rejected.addAll(rejected);
        return WordPack(source: source, langs: {'fr': l});
      }

      final merged = WordPack.merge([
        pack('aaaaaaaa', {'arya': 5, 'zorvan': 3}, fixes: {'rnaison': ('maison', 2)}),
        pack('aaaaaaaa', {'zorvan': 4}), // même téléphone : compte une fois
        pack('bbbbbbbb', {'arya': 3, 'carnion': 3}, fixes: {'rnaison': ('maison', 3)}),
        pack('cccccccc', {'carnion': 3}, fixes: {'rnaison': ('raison', 2)}),
        pack('dddddddd', {}, rejected: ['carnion']),
        pack('eeeeeeee', {}, rejected: ['carnion']),
      ]);
      expect(merged.sources, 5);
      final fr = merged.langs['fr']!;
      expect(fr.words, {'arya': 2}); // zorvan : 1 téléphone ; carnion : 2 pour, 2 contre
      expect(fr.fixes['rnaison'], ('maison', 2));
      expect(fr.rejected, contains('carnion'));
      // La fusion se relit et s'importe comme une liste ordinaire.
      final back = WordPack.parse(merged.encode());
      expect(back.sources, 5);
      final d = dict();
      final l = WordLearner()..bind('fr', d);
      expect(l.importPack(back).words, 1);
      expect(d.contains('arya'), isTrue);
    });

    test('identifiant anonyme : aléatoire, 32 chiffres hexadécimaux', () {
      final a = WordPack.newSource(), b = WordPack.newSource();
      expect(a.length, 32);
      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(a), isTrue);
      expect(a == b, isFalse);
    });
  });

  group('Mots partagés par le dépôt GitHub (29/11/2026)', () {
    WordList dict() => WordList.fromWords(['je', 'tu', 'merci', 'viens', 'non', 'oui', 'va', 'es', 'maison']);
    const config = '{"format":"voxliso-shared-config","version":1,'
        '"relay":"https://voxliso-mots.exemple.workers.dev","upload":true}';
    const shared = '{"format":"voxliso-words","version":1,"source":"","sources":4,'
        '"langs":{"fr":{"words":{"daenor":4,"kelmira":3},"fixes":{"rnaison":["maison",3]}}}}';

    late _MemoryStore store;
    late List<String> calls;
    late Map<String, HttpResult> answers;
    Future<HttpResult> http(String method, Uri url, {String? body}) async {
      calls.add('$method ${url.path}${body == null ? '' : ' $body'}');
      return answers['$method ${url.path}'] ?? (status: 404, body: '');
    }

    setUp(() {
      store = _MemoryStore();
      calls = [];
      answers = {
        'GET /sairus95/VoxLiso/main/shared/mots-communs.json': (status: 200, body: shared),
        'GET /sairus95/VoxLiso/main/shared/config.json': (status: 200, body: config),
        'POST /v1/packs': (status: 200, body: '{"ok":true}'),
        'DELETE /v1/packs': (status: 200, body: '{"ok":true}'),
      };
    });

    test('liste commune reçue une fois, mots à confirmer ; pas réimportée si inchangée', () async {
      final d = dict();
      final l = WordLearner()..bind('fr', d);
      var saved = 0;
      final sync = WordSync(store: store, learner: l, http: http, onLearnedChanged: () => saved++);
      final t0 = DateTime(2026, 11, 29, 12);
      final r = await sync.run(now: t0);
      expect(r.imported, 2);
      expect(r.fixes, 1);
      expect(d.contains('daenor'), isTrue);
      expect(l.isConfirmed('fr', 'daenor'), isFalse);
      expect(store.sharedWordsCount, 2);
      expect(saved, 1);
      // Moins de 20 h après : rien n'est téléchargé.
      calls.clear();
      await sync.run(now: t0.add(const Duration(hours: 5)));
      expect(calls, isEmpty);
      // Le lendemain, même liste : téléchargée mais pas réimportée.
      final r2 = await sync.run(now: t0.add(const Duration(hours: 21)));
      expect(r2.imported, 0);
      expect(saved, 1);
      // Partage désactivé par défaut : rien n'est envoyé.
      expect(calls.any((c) => c.startsWith('POST')), isFalse);
    });

    test('partage accepté : liste anonyme envoyée, pas renvoyée sans changement', () async {
      final d = dict();
      final l = WordLearner()..bind('fr', d);
      for (final t in ['Merci Arya.', 'Viens Arya.', 'Non Arya.', 'Oui Arya.', 'Va Arya.', 'Tu es Arya.']) {
        l.observe('fr', t, dict: d, readings: [OcrReading(t), OcrReading(t)]);
      }
      store.shareWordsOnline = true;
      store.useSharedWords = false;
      final sync = WordSync(store: store, learner: l, http: http, appVersion: '1.0.115');
      final t0 = DateTime(2026, 11, 29, 12);
      final r = await sync.run(now: t0);
      expect(r.uploaded, isTrue);
      final post = calls.firstWhere((c) => c.startsWith('POST /v1/packs'));
      final sent = WordPack.parse(post.substring('POST /v1/packs '.length));
      expect(sent.source, store.shareId);
      expect(sent.langs['fr']!.words.keys, ['arya']);
      expect(post.contains('merci'), isFalse); // aucune phrase
      // Le lendemain, rien de nouveau : pas d'envoi.
      calls.clear();
      final r2 = await sync.run(now: t0.add(const Duration(hours: 21)));
      expect(r2.uploaded, isFalse);
      expect(calls.any((c) => c.startsWith('POST')), isFalse);
      // 8 jours plus tard : renvoyée (le relais oublie au bout de 400 jours).
      final r3 = await sync.run(now: t0.add(const Duration(days: 8)));
      expect(r3.uploaded, isTrue);
    });

    test('relais pas en ligne ou envois suspendus : rien n\'est envoyé', () async {
      final l = WordLearner()..bind('fr', dict());
      store.shareWordsOnline = true;
      final sync = WordSync(store: store, learner: l, http: http);
      for (final c in [
        '{"format":"voxliso-shared-config","version":1,"relay":"","upload":false}',
        '{"format":"voxliso-shared-config","version":1,"relay":"https://r.workers.dev","upload":false}',
        '{"format":"voxliso-shared-config","version":1,"relay":"http://r.workers.dev","upload":true}',
        'pas du json',
      ]) {
        answers['GET /sairus95/VoxLiso/main/shared/config.json'] = (status: 200, body: c);
        final r = await sync.run(force: true);
        expect(r.uploaded, isFalse);
        expect(r.message, contains('pas encore disponible'));
      }
      expect(calls.any((c) => c.startsWith('POST')), isFalse);
    });

    test('partage arrêté : liste effacée du relais, réessayé sans réseau', () async {
      final l = WordLearner()..bind('fr', dict());
      store.wordsUploadHash = 'deja-envoye';
      final sync = WordSync(store: store, learner: l, http: http);
      answers.remove('DELETE /v1/packs');
      expect(await sync.deleteRemote(), isFalse);
      expect(store.wordsUploadHash, 'deja-envoye');
      answers['DELETE /v1/packs'] = (status: 200, body: '{"ok":true}');
      await sync.run(force: true); // réessai à la synchronisation suivante
      expect(calls.where((c) => c.startsWith('DELETE')).length, 2);
      expect(calls.last.contains(store.shareId), isTrue);
      expect(store.wordsUploadHash, '');
    });

    test('pas de réseau ou liste abîmée : pas d\'erreur, apprentissage coupé : rien', () async {
      final l = WordLearner()..bind('fr', dict());
      final failing = WordSync(
          store: store,
          learner: l,
          http: (m, u, {body}) async => throw const SocketException('hors ligne'));
      expect((await failing.run(force: true)).message, contains('pas de réseau'));
      answers['GET /sairus95/VoxLiso/main/shared/mots-communs.json'] = (status: 200, body: '{"format":"x"}');
      final r = await WordSync(store: store, learner: l, http: http).run(force: true);
      expect(r.imported, 0);
      store.learnWords = false;
      calls.clear();
      await WordSync(store: store, learner: l, http: http).run(force: true);
      expect(calls, isEmpty);
    });

    test('question du partage : une seule fois, seulement si utile', () {
      expect(shouldAskShareWords(asked: false, learnWords: true, sharing: false), isTrue);
      expect(shouldAskShareWords(asked: true, learnWords: true, sharing: false), isFalse);
      expect(shouldAskShareWords(asked: false, learnWords: false, sharing: false), isFalse);
      expect(shouldAskShareWords(asked: false, learnWords: true, sharing: true), isFalse);
      expect(kShareWordsExplanation, contains('Jamais envoyé'));
    });

    test('export du relais relu par l\'outil de fusion', () {
      final packs = WordPack.parseMany('{"format":"voxliso-words-export","count":2,"packs":['
          '{"format":"voxliso-words","version":1,"source":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","langs":{"fr":{"words":{"daenor":3}}}},'
          '{"format":"autre"},'
          '{"format":"voxliso-words","version":1,"source":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","langs":{"fr":{"words":{"daenor":2}}}}]}');
      expect(packs.length, 2);
      final merged = WordPack.merge(packs, created: '2026-11-29');
      expect(merged.langs['fr']!.words, {'daenor': 2});
      final again = WordPack.merge(packs, created: '2026-11-30');
      expect(again.sameContent(merged), isTrue);
      expect(WordPack.parse(shared).sameContent(merged), isFalse);
    });
  });

  group('Modèle de langue renforcé (30/11/2026)', () {
    test('base de départ lue : suites de 2 et 3 mots, apostrophes simplifiées', () {
      final base = BaseLanguageModel.parse("je ne\t3\nje ne sais\t3\nd'un homme\t2\nmauvaise ligne\nun deux trois quatre\t3\n");
      expect(base.pairs['je|ne'], 3);
      expect(base.triples['je|ne|sais'], 3);
      expect(base.pairs['d un|homme'], 2);
      expect(base.pairs.length, 2);
      expect(base.triples.length, 1);
      expect(BaseLanguageModel.languages, containsAll(['fr', 'en', 'de', 'es', 'it']));
    });

    test('la base sert dès le premier film ; ce qui est appris ici compte plus', () {
      final l = WordLearner();
      expect(l.contextFor('fr'), isNull);
      l.setBase('fr', BaseLanguageModel.parse('ne sais\t2\nje ne sais\t3\n'));
      final ctx = l.contextFor('fr')!;
      expect(ctx.follows('ne', 'sais'), 0.5);
      expect(ctx.follows3('je', 'ne', 'sais'), 0.75);
      expect(ctx.follows('ne', 'sait'), 0.0);
      // Apprentissage coupé : la base reste (elle n'est pas apprise).
      l.enabled = false;
      expect(l.contextFor('fr')!.follows3('je', 'ne', 'sais'), 0.75);
    });

    test('suites de 3 mots apprises sur les sous-titres nets', () {
      final d = WordList.fromWords(['je', 'ne', 'sais', 'pas', 'non', 'oui', 'tu', 'il', 'sait']);
      final l = WordLearner();
      for (final t in ['Je ne sais pas.', 'Non, je ne sais pas.', 'Oui, je ne sais pas.', 'Tu sais, je ne sais pas.']) {
        l.observe('fr', t, dict: d, readings: [OcrReading(t), OcrReading(t)]);
      }
      final ctx = l.contextFor('fr')!;
      expect(ctx.follows3('je', 'ne', 'sais'), 1.0);
      expect(ctx.follows3('ne', 'sais', 'pas'), 1.0);
      expect(ctx.follows3('il', 'ne', 'sait'), 0.0);
      // Mémorisées et relues.
      final back = WordLearner.fromJson(l.toJson());
      expect(back.contextFor('fr')!.follows3('je', 'ne', 'sais'), 1.0);
    });

    test('vote : la suite de 3 mots départage deux vrais mots', () {
      final d = WordList.fromWords(['je', 'ne', 'sais', 'sait', 'pas']);
      final readings = [const OcrReading('je ne sait pas'), const OcrReading('je ne sais pas')];
      expect(ReadingVote.combine(readings, dict: d), 'je ne sait pas');
      final l = WordLearner()..setBase('fr', BaseLanguageModel.parse('je ne sais\t3\n'));
      expect(ReadingVote.combine(readings, dict: d, context: l.contextFor('fr')), 'je ne sais pas');
    });

    test('correction : le mot qui s\'enchaîne passe devant le plus courant', () {
      final d = WordList.fromWords(['je', 'ne', 'sais', 'pis', 'pas']);
      expect(SpellFixer.fix('je ne sais pais', d, lang: 'fr'), 'je ne sais pis');
      final l = WordLearner()..setBase('fr', BaseLanguageModel.parse('sais pas\t3\n'));
      final ctx = l.contextFor('fr');
      expect(SpellFixer.fix('je ne sais pais', d, lang: 'fr', context: ctx), 'je ne sais pas');
      // Pas à travers une fin de phrase.
      expect(SpellFixer.fix('je ne sais. Pais', d, lang: 'fr', context: ctx), 'je ne sais. Pis');
      // Sans mot à corriger, rien ne change.
      expect(SpellFixer.fix('je ne sais pas', d, lang: 'fr', context: ctx), 'je ne sais pas');
    });
  });

  group('Bouts de phrase et enchaînements de mots (30/11/2026)', () {
    final fr = WordList.fromWords([
      'je', 'ne', 'sais', 'sait', 'pas', 'que', 'tu', 'fais', 'qu', 'est', 'ce', 'ca', 'va', 'il',
      'a', 'la', 'clé', "aujourd'hui", 'demain', 'déjà', 'deja', 'fini',
    ]);
    final book = PhraseBook.build('fr');

    test('un mot mal lu dans une expression connue est réparé grâce à ses voisins', () {
      expect(book.fix("qu'est-ce qne tu fais", fr), "qu'est-ce que tu fais");
      expect(book.fix("Qu'est-ce qne tu fais ?", fr), "Qu'est-ce que tu fais ?");
      expect(book.fix('- Je ne sals pas.', fr), '- Je ne sais pas.');
    });

    test('accents remis seulement sur les fautes connues, dans une expression', () {
      expect(book.fix('Ca va ?', fr), 'Ça va ?');
      expect(book.fix("C'est deja fini.", fr), "C'est déjà fini.");
      // « a » est un vrai mot : jamais changé, même à côté de « demain ».
      expect(book.fix('Il a demain.', fr), 'Il a demain.');
    });

    test('un mot du dictionnaire n\'est jamais changé, ni à travers une fin de phrase', () {
      expect(book.fix('je ne sait pas', fr), 'je ne sait pas');
      expect(book.fix('Il a la clé.', fr), 'Il a la clé.');
      expect(book.fix('Je ne. Sals pas', fr), 'Je ne. Sals pas');
      final es = WordList.fromWords(['lo', 'que', 'pasa', 'qué']);
      expect(PhraseBook.build('es').fix('lo que pasa', es), 'lo que pasa');
    });

    test('mots coupés en deux recollés', () {
      expect(book.fix("C'est pour aujour d'hui.", fr), "C'est pour aujourd'hui.");
      // Deux vrais mots : laissés.
      expect(book.fix('je sais pas', fr), 'je sais pas');
    });

    test('suites de 3 mots de la base de départ utilisées comme bouts de phrase', () {
      final d = WordList.fromWords(['il', 'faut', 'partir', 'partie']);
      final withBase = PhraseBook.build('xx', base: BaseLanguageModel.parse('il faut partir\t3\n'));
      expect(withBase.fix('Il faut partlr.', d), 'Il faut partir.');
      expect(PhraseBook.build('xx').fix('Il faut partlr.', d), 'Il faut partlr.');
    });

    test('expressions écrites pour les 6 langues principales', () {
      for (final l in ['fr', 'en', 'de', 'es', 'it', 'pt']) {
        expect(kExpressions[l], isNotEmpty);
        expect(PhraseBook.build(l).isEmpty, isFalse);
      }
    });
  });

  group('« Mal lu » (01/12/2026)', () {
    test('image PNG en niveaux de gris lisible', () {
      final px = Uint8List.fromList([0, 64, 128, 255, 10, 20]);
      final png = encodeGrayPng(3, 2, px);
      expect(png.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
      final bd = ByteData.sublistView(png);
      expect(String.fromCharCodes(png.sublist(12, 16)), 'IHDR');
      expect(bd.getUint32(16), 3);
      expect(bd.getUint32(20), 2);
      final idatLen = bd.getUint32(33);
      expect(String.fromCharCodes(png.sublist(37, 41)), 'IDAT');
      final raw = ZLibCodec().decode(png.sublist(41, 41 + idatLen));
      expect(raw, [0, 0, 64, 128, 0, 255, 10, 20]);
      expect(String.fromCharCodes(png.sublist(png.length - 8, png.length - 4)), 'IEND');
    });

    test('image du capteur remise à l\'endroit', () {
      // 3 × 2 : a b c / d e f
      final raw = Uint8List.fromList([1, 2, 3, 4, 5, 6]);
      final r90 = rotateGray(raw, 3, 2, 90);
      expect([r90.width, r90.height], [2, 3]);
      expect(r90.pixels, [4, 1, 5, 2, 6, 3]);
      final r180 = rotateGray(raw, 3, 2, 180);
      expect(r180.pixels, [6, 5, 4, 3, 2, 1]);
      final r270 = rotateGray(raw, 3, 2, 270);
      expect([r270.width, r270.height], [2, 3]);
      expect(r270.pixels, [3, 6, 2, 5, 1, 4]);
      expect(rotateGray(raw, 3, 2, 0).pixels, raw);
    });

    test('corrections décrites mot par mot', () {
      expect(describeChanges('correction', 'je ne sais pais', 'je ne sais pas'), ['correction : pais → pas']);
      expect(describeChanges('x', 'a b', 'a b'), isEmpty);
      expect(describeChanges('bout de phrase', 'aujour d\'hui', "aujourd'hui"),
          ["bout de phrase : aujour d'hui → aujourd'hui"]);
    });

    test('signalements gardés avec leur image, taux d\'erreur, relus, effacés', () async {
      final dir = await Directory.systemTemp.createTemp('mal-lu');
      try {
        final log = await MisreadLog.open(dir);
        final now = DateTime(2026, 12, 1, 20);
        for (var i = 0; i < 4; i++) {
          log.countSaid(now);
        }
        log.countSaid(now.subtract(const Duration(days: 10)));
        await log.add(
          MisreadReport(time: now, lang: 'fr', mode: 'camera', said: 'Je ne sais pis.', read: 'Je ne sais pais.',
              readings: ['Je ne sais pais.'], changes: ['correction : pais. → pis.'], image: 'mal-lu-1.png'),
          png: encodeGrayPng(2, 2, Uint8List(4)),
        );
        expect(log.rate(now: now), (1, 4));
        expect(log.filesToSend().length, 2);
        expect(await log.filesToSend()[1].exists(), isTrue);
        final again = await MisreadLog.open(dir);
        expect(again.reports.single.said, 'Je ne sais pis.');
        expect(again.reports.single.changes, ['correction : pais. → pis.']);
        expect(again.rate(now: now), (1, 4));
        await again.clear();
        expect(again.reports, isEmpty);
        expect(await again.filesToSend().first.exists(), isTrue); // le fichier JSON reste
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('au plus 200 signalements : les plus anciens et leurs images partent', () async {
      final dir = await Directory.systemTemp.createTemp('mal-lu');
      try {
        final log = MisreadLog(dir);
        for (var i = 0; i < MisreadLog.maxReports + 2; i++) {
          await log.add(
            MisreadReport(time: DateTime(2026, 12, 1, 20, 0, i), lang: 'fr', mode: 'camera', said: '$i', read: '$i',
                image: 'i$i.png'),
            png: encodeGrayPng(2, 2, Uint8List(4)),
          );
        }
        expect(log.reports.length, MisreadLog.maxReports);
        expect(log.reports.first.said, '2');
        expect(await File('${dir.path}/i0.png').exists(), isFalse);
        expect(await File('${dir.path}/i2.png').exists(), isTrue);
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('l\'IA en tient compte : mots appris de la phrase et erreurs appliquées affaiblis', () {
      final d = WordList.fromWords(['merci', 'viens', 'non', 'oui', 'va', 'tu', 'es', 'je', 'la', 'maison', 'rentre', 'est', 'elle']);
      final l = WordLearner();
      for (final t in ['Merci Zorvan.', 'Viens Zorvan.', 'Non Zorvan.']) {
        l.observe('fr', t, dict: d, readings: [OcrReading(t), OcrReading(t)]);
      }
      for (final t in ['Merci Arya.', 'Viens Arya.', 'Non Arya.', 'Oui Arya.', 'Va Arya.', 'Tu es Arya.']) {
        l.observe('fr', t, dict: d, readings: [OcrReading(t), OcrReading(t)]);
      }
      for (final t in ['je rentre à la maison', 'elle est à la maison']) {
        l.observe('fr', t, dict: d, readings: [OcrReading(t.replaceFirst('maison', 'rnaison')), OcrReading(t)]);
      }
      expect(l.penalize('fr', 'Zorvan et Arya.'), isEmpty);
      expect(l.penalize('fr', 'Zorvan et Arya !', applied: [('rnaison', 'maison')]), ['zorvan']);
      expect(d.contains('zorvan'), isFalse); // à confirmer, signalé 2 fois : oublié
      expect(l.isBlocked('fr', 'zorvan'), isTrue);
      expect(d.contains('arya'), isTrue); // confirmé 3 fois : tient bon
      expect(l.applyFixes('fr', 'la rnaison', dict: d), 'la rnaison'); // erreur apprise affaiblie
    });
  });
}

class _MemoryStore implements WordSyncStore {
  @override
  bool learnWords = true;
  @override
  bool useSharedWords = true;
  @override
  bool shareWordsOnline = false;
  @override
  String shareId = 'c0ffee00c0ffee00c0ffee00c0ffee00';
  @override
  String sharedWordsHash = '';
  @override
  int sharedWordsCount = 0;
  @override
  int wordsSyncAt = 0;
  @override
  String wordsUploadHash = '';
  @override
  int wordsUploadAt = 0;
}
