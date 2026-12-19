import 'package:flutter_test/flutter_test.dart';
import 'package:voxliso/ai_stats.dart';
import 'package:voxliso/reading_vote.dart';
import 'package:voxliso/spell_fixer.dart';
import 'package:voxliso/subtitle_tracker.dart';
import 'package:voxliso/word_learner.dart';

/// Retour du 07/12/2026 : « l'apprentissage ne fonctionne plus et impossible
/// de l'évaluer ».
void main() {
  final dict = WordList.fromWords([
    'non', 'merci', 'je', 'ne', 'sais', 'pas', 'quoi', 'faire', 'tu', 'viens', 'ce', 'soir', 'allez',
  ]);

  group('Apprentissage : toutes les lectures d\'un sous-titre', () {
    SubtitleTracker tracker() => SubtitleTracker()
      ..fastClean = true
      ..dictionary = () => dict;

    test('dit dès la 1re image, il garde ses lectures jusqu\'à ce qu\'il disparaisse', () {
      final t = tracker();
      // « Lucia » compte comme un nom : dit dès la 1re image (une seule lecture).
      expect(t.push('Lucia, tu viens ce soir ?'), 'Lucia, tu viens ce soir ?');
      final id = t.emitted;
      expect(t.lastReadings.length, 1);
      expect(t.takeFinished(), isEmpty);
      t.push('Lucia, tu viens ce soir ?');
      t.push('Lucia, tu viens ce soir ?');
      expect(t.takeFinished(), isEmpty); // toujours affiché
      t.push('Non merci.'); // nouveau sous-titre
      final done = t.takeFinished();
      expect(done.single.id, id);
      expect(done.single.readings.length, 3);
    });

    test('fini aussi quand l\'écran se vide, ou quand la lecture s\'arrête', () {
      final t = tracker();
      t.push('Je ne sais pas.');
      t.push('Je ne sais pas.');
      t.push('');
      t.push('');
      expect(t.takeFinished().single.readings.length, 2);
      t.push('Allez, viens.');
      t.finishCurrent();
      t.finishCurrent(); // une seule fois
      expect(t.takeFinished().single.readings.length, 1);
      expect(t.takeFinished(), isEmpty);
    });

    test('un nom vu 3 fois dans un sous-titre (3 images) compte comme 3 lectures sûres', () {
      final d = WordList.fromWords(['tu', 'viens', 'ce', 'soir', 'non', 'merci', 'allez']);
      final l = WordLearner();
      final lines = ['Lucia, tu viens ce soir ?', 'Non merci, Lucia.', 'Allez, Lucia !'];
      // Avant : 1 lecture (dit à la 1re image) -> 0,5 par sous-titre, pas appris.
      for (final t in lines) {
        l.observe('fr', t, dict: d, readings: [OcrReading(t, frame: 1)]);
      }
      expect(l.learnedTotal, 0);
      // Maintenant : les lectures des images suivantes sont gardées.
      final l2 = WordLearner();
      for (final t in lines) {
        l2.observe('fr', t, dict: d, readings: [for (var f = 1; f <= 3; f++) OcrReading(t, frame: f)]);
      }
      expect(l2.learnedTotal, 1);
    });

    test('une image floue sur dix ne contredit pas un mot appris', () {
      final d = WordList.fromWords(['tu', 'viens', 'ce', 'soir', 'non', 'merci', 'allez']);
      final l = WordLearner();
      for (final t in ['Lucia, tu viens ce soir ?', 'Non merci, Lucia.', 'Allez, Lucia !']) {
        l.observe('fr', t, dict: d, readings: [for (var f = 1; f <= 3; f++) OcrReading(t, frame: f)]);
      }
      expect(l.learnedTotal, 1);
      // « Lucie » est un mot de la liste : une lecture « Lucie » contredit « Lucia ».
      final d2 = WordList.fromWords(['tu', 'viens', 'ce', 'soir', 'non', 'merci', 'allez', 'lucie']);
      for (var i = 0; i < 4; i++) {
        final t = 'Lucia, tu viens ce soir ? $i';
        l.observe('fr', t, dict: d2, readings: [
          for (var f = 1; f <= 9; f++) OcrReading(t, frame: f),
          OcrReading('Lucie, tu viens ce soir ? $i', frame: 10),
        ]);
      }
      expect(l.forgottenTotal, 0);
    });
  });

  group('Évolution de l\'IA : film enregistré en cours de route', () {
    AiStats film(int n, {DateTime? at}) {
      final st = AiStats()..startSession(at ?? DateTime(2026, 12, 7, 20), learnedTotal: 5);
      for (var i = 0; i < n; i++) {
        st.addSubtitle(said: 'Tu viens ce soir', lang: 'fr', dict: dict);
      }
      return st;
    }

    test('application fermée pendant la lecture : le film est gardé', () {
      final st = film(12);
      st.checkpoint(DateTime(2026, 12, 7, 20, 30), learnedTotal: 7);
      expect(st.current!.learned, 2);
      final back = AiStats.decode(st.encode());
      expect(back.running, isFalse);
      expect(back.sessions.single.subtitles, 12);
      expect(back.sessions.single.learned, 2);
      expect(back.sessions.single.end, DateTime(2026, 12, 7, 20, 30));
    });

    test('rouverte pendant la lecture : le même film continue', () {
      final st = film(12);
      st.checkpoint(DateTime(2026, 12, 7, 20, 30), learnedTotal: 7);
      final back = AiStats.decode(st.encode());
      // Après redémarrage, le compteur de l'IA repart de 0.
      back.resumeSession(DateTime(2026, 12, 7, 20, 35), learnedTotal: 0);
      expect(back.sessions, isEmpty);
      expect(back.current!.subtitles, 12);
      back.addSubtitle(said: 'Non merci', lang: 'fr', dict: dict);
      final f = back.endSession(DateTime(2026, 12, 7, 21), learnedTotal: 3)!;
      expect(f.subtitles, 13);
      expect(f.learned, 5);
      expect(back.sessions.length, 1);
    });

    test('rouverte bien plus tard : nouvelle session ; une courte compte aussi', () {
      final st = film(12);
      st.checkpoint(DateTime(2026, 12, 7, 20, 30));
      final back = AiStats.decode(st.encode());
      back.resumeSession(DateTime(2026, 12, 7, 23));
      expect(back.current!.subtitles, 0);
      expect(back.sessions.length, 1); // l'ancienne est gardée
      final short = film(3)..checkpoint(DateTime(2026, 12, 7, 20, 5));
      final back2 = AiStats.decode(short.encode());
      expect(back2.sessions.single.subtitles, 3); // par session depuis le 19/12
      back2.resumeSession(DateTime(2026, 12, 7, 20, 10));
      expect(back2.sessions, isEmpty);
      expect(back2.current!.subtitles, 3);
    });

    test('diagnostic : sous-titres dits et comptés depuis l\'ouverture', () {
      final st = AiStats();
      st.addSubtitle(said: 'Non merci', lang: 'fr', dict: dict); // aucun film
      st.startSession(DateTime(2026, 12, 10, 20));
      st.addSubtitle(said: 'Non merci', lang: 'fr', dict: dict);
      expect(st.spoken, 2);
      expect(st.counted, 1);
    });

    test('nouvelle lecture : le film interrompu reste compté une seule fois', () {
      final st = film(12)..checkpoint(DateTime(2026, 12, 7, 20, 30));
      final back = AiStats.decode(st.encode());
      back.startSession(DateTime(2026, 12, 8, 20));
      expect(back.sessions.length, 1);
      expect(AiStats.decode(back.encode()).sessions.length, 1);
    });
  });
}
