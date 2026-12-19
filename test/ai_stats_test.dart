import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:voxliso/ai_stats.dart';
import 'package:voxliso/reading_pipeline.dart';
import 'package:voxliso/reading_vote.dart';
import 'package:voxliso/spell_fixer.dart';
import 'package:voxliso/word_learner.dart';

void main() {
  final dict = WordList.fromWords(['je', 'tu', 'viens', 'la', 'maison', 'merci', 'non', 'oui', 'de', 'à']);

  /// Un film de [n] sous-titres le [day] (mois de décembre 2026).
  AiSession? film(AiStats st, int day, int n,
      {String said = 'Je viens de la maison', Map<String, int> counts = const {}, int learned = 0}) {
    st.startSession(DateTime(2026, 12, day, 20), learnedTotal: 10, forgottenTotal: 2);
    for (var i = 0; i < n; i++) {
      st.addSubtitle(said: said, lang: 'fr', dict: dict, counts: counts);
    }
    return st.endSession(DateTime(2026, 12, day, 22), learnedTotal: 10 + learned, forgottenTotal: 2);
  }

  group('Évolution de l\'IA', () {
    test('par session (19/12) : chaque lecture compte, même courte ; sans sous-titre, rien', () {
      final st = AiStats();
      expect(film(st, 1, 0), isNull);
      expect(st.sessions, isEmpty);
      expect(film(st, 1, 3), isNotNull);
      expect(st.sessions.single.subtitles, 3);
    });

    test('mots reconnus, réparations, mots appris et oubliés', () {
      final st = AiStats();
      st.startSession(DateTime(2026, 12, 1, 20), learnedTotal: 4, forgottenTotal: 1);
      for (var i = 0; i < 10; i++) {
        st.addSubtitle(
          said: 'Je viens de la rnaison', // 5 mots, 4 reconnus
          lang: 'fr',
          dict: dict,
          counts: {kLearnedFix: 1, kPhrase: i.isEven ? 1 : 0, kCorrection: 2, kPunctuation: 3},
        );
      }
      st.markMisread();
      final f = st.endSession(DateTime(2026, 12, 1, 21), learnedTotal: 7, forgottenTotal: 2)!;
      expect(f.subtitles, 10);
      expect(f.words, 50);
      expect(f.known, 40);
      expect(f.knownPercent, 80);
      expect(f.learnedFixes, 10);
      expect(f.phrases, 5);
      expect(f.corrections, 20);
      expect(f.repairs, 35); // la ponctuation n'est pas une réparation de l'IA
      expect(f.learned, 3);
      expect(f.forgotten, 1);
      expect(f.misreads, 1);
      expect(f.mainLang, 'fr');
    });

    test('mots d\'une lettre ignorés ; pas de dictionnaire : seulement les sous-titres', () {
      final st = AiStats()..startSession(DateTime(2026, 12, 1));
      st.addSubtitle(said: 'à la maison', lang: 'fr', dict: dict);
      st.addSubtitle(said: '你好', lang: 'zh', dict: null);
      for (var i = 0; i < 8; i++) {
        st.addSubtitle(said: 'oui', lang: 'fr', dict: dict);
      }
      final f = st.endSession(DateTime(2026, 12, 1, 1))!;
      expect(f.words, 10);
      expect(f.known, 10);
      expect(f.langs, {'fr': 9, 'zh': 1});
    });

    test('semaines : du lundi au dimanche, les 8 dernières', () {
      expect(AiStats.mondayOf(DateTime(2026, 12, 6, 23)), DateTime(2026, 11, 30));
      expect(AiStats.mondayOf(DateTime(2026, 12, 7)), DateTime(2026, 12, 7));
      expect(AiStats.mondayOf(DateTime(2027, 1, 1)), DateTime(2026, 12, 28));
      final st = AiStats();
      film(st, 1, 10, said: 'Je viens de la rnaison'); // semaine du 30/11 : 80 %
      film(st, 3, 10, said: 'Je viens de la rnaison');
      film(st, 8, 10); // semaine du 7/12 : 100 %
      final ws = st.weeks(now: DateTime(2026, 12, 9));
      expect(ws.length, 8);
      expect(ws.last.monday, DateTime(2026, 12, 7));
      expect(ws.last.sessionCount, 1);
      expect(ws.last.knownPercent, 100);
      expect(ws[6].monday, DateTime(2026, 11, 30));
      expect(ws[6].sessionCount, 2);
      expect(ws[6].knownPercent, 80);
      expect(ws.first.sessionCount, 0);
    });

    test('résumé : comparaison avec la semaine précédente', () {
      final st = AiStats();
      expect(st.summary(), contains('Pas encore de session'));
      film(st, 1, 10, said: 'Je viens de la rnaison', counts: {kCorrection: 1}, learned: 2);
      expect(st.summary(now: DateTime(2026, 12, 2)), startsWith('Cette semaine : 1 session(s), 80 %'));
      film(st, 8, 10, counts: {kLearnedFix: 1});
      final s = st.summary(now: DateTime(2026, 12, 9));
      expect(s, contains('100 % de mots reconnus (+20 point(s)'));
      expect(s, contains('10 réparation(s) (100 pour 100 sous-titres)'));
      expect(s, contains('Aucune lecture signalée'));
      expect(st.summary(now: DateTime(2026, 12, 16)), startsWith('Pas encore de session cette semaine'));
    });

    test('enregistrement et relecture ; texte abîmé : statistiques vides', () {
      final st = AiStats();
      film(st, 1, 12, counts: {kPhrase: 1}, learned: 1);
      st.sessions.first.misreads = 2;
      final back = AiStats.decode(st.encode());
      expect(back.sessions.length, 1);
      final f = back.sessions.first;
      expect(f.start, DateTime(2026, 12, 1, 20));
      expect(f.end, DateTime(2026, 12, 1, 22));
      expect(f.subtitles, 12);
      expect(f.knownPercent, 100);
      expect(f.phrases, 12);
      expect(f.learned, 1);
      expect(f.misreads, 2);
      expect(f.langs, {'fr': 12});
      expect(AiStats.decode('{abîmé').sessions, isEmpty);
      expect(AiStats.decode(null).sessions, isEmpty);
    });

    test('lecture relancée moins de 15 minutes après : la même session', () {
      final st = AiStats();
      final t0 = DateTime(2026, 12, 19, 10);
      void read(DateTime start, int n, DateTime end) {
        st.startSession(start);
        for (var i = 0; i < n; i++) {
          st.addSubtitle(said: 'Je viens de la maison', lang: 'fr', dict: dict);
        }
        st.endSession(end);
      }

      read(t0, 6, t0.add(const Duration(minutes: 5)));
      expect(st.sessions.single.subtitles, 6);
      // Relancée 10 minutes après (téléphone verrouillé) : elle continue.
      read(t0.add(const Duration(minutes: 15)), 5, t0.add(const Duration(minutes: 20)));
      expect(st.sessions.single.subtitles, 11);
      expect(st.sessions.single.start, t0);
      // Bien plus tard : nouvelle session.
      read(t0.add(const Duration(hours: 1)), 4, t0.add(const Duration(hours: 1, minutes: 2)));
      expect(st.sessions.length, 2);
      final back = AiStats.decode(st.encode());
      expect(back.sessions.map((s) => s.subtitles), [11, 4]);
    });

    test('session pas terminée proprement : gardée quand la lecture suivante commence', () {
      final st = AiStats()..startSession(DateTime(2026, 12, 19, 10));
      for (var i = 0; i < 12; i++) {
        st.addSubtitle(said: 'Non merci', lang: 'fr', dict: dict);
      }
      st.startSession(DateTime(2026, 12, 19, 11));
      expect(st.sessions.single.subtitles, 12);
      expect(st.current!.subtitles, 0);
    });

    test('lecture courte gardée par la v1.1.035 : relue comme une session', () {
      final short = AiSession(start: DateTime(2026, 12, 19, 9), end: DateTime(2026, 12, 19, 9, 5), subtitles: 4);
      final old = '{"version":1,"sessions":[],"pending":${jsonEncode(short.toJson())}}';
      expect(AiStats.decode(old).sessions.single.subtitles, 4);
    });

    test('au plus 300 films gardés', () {
      final st = AiStats();
      for (var i = 0; i < AiStats.maxSessions + 5; i++) {
        film(st, 1 + i % 28, 10);
      }
      expect(st.sessions.length, AiStats.maxSessions);
    });

    test('compteurs de l\'IA : mot appris, puis oublié parce que faux', () {
      final d = WordList.fromWords(['je', 'tu', 'viens', 'merci', 'non', 'oui', 'elle', 'est', 'va']);
      OcrReading r(String t) => OcrReading(t);
      final l = WordLearner();
      for (final t in ['Arya, viens !', 'Merci Arya.', 'Non, Arya.']) {
        l.observe('fr', t, dict: d, readings: [r(t), r(t)]);
      }
      expect(l.learnedTotal, 1);
      expect(l.forgottenTotal, 0);
      var forgotten = <String>[];
      for (var i = 0; i < 6 && forgotten.isEmpty; i++) {
        forgotten = l.penalize('fr', 'Merci Arya.');
      }
      expect(forgotten, ['arya']);
      expect(l.forgottenTotal, 1);
      // « Oublier » à la main n'est pas une erreur de l'IA.
      for (final t in ['Oui Bran.', 'Elle est Bran.', 'Va Bran.']) {
        l.observe('fr', t, dict: d, readings: [r(t), r(t)]);
      }
      expect(l.learnedTotal, 2);
      l.forget('fr', 'bran');
      expect(l.forgottenTotal, 1);
    });
  });
}
