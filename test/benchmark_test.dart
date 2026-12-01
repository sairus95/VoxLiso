// Banc d'essai de l'IA (01/12/2026) : à chaque version, des dialogues de
// référence (test/bench/corpus.dart) abîmés comme par la caméra
// (test/bench/noise.dart) passent dans la chaîne de VoxLiso (vote entre
// lectures, apprentissage, ponctuation, erreurs apprises, bouts de phrase,
// correction avec le contexte : lib/reading_pipeline.dart), et on compte le
// pourcentage de mots justes, dans 4 situations :
//   off    : IA coupée (vote et dictionnaire seulement, comme avant l'IA) ;
//   base   : base de départ (suites de mots, bouts de phrase), rien d'appris ;
//   film1  : après 1 film d'apprentissage ;
//   film10 : après 10 films d'apprentissage.
// Résultat : build/benchmark.json (lu par tool/bench/report.py dans la
// compilation GitHub : tableau, courbe benchmark/courbe.svg, alerte si recul).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:voxliso/language_model.dart';
import 'package:voxliso/phrase_book.dart';
import 'package:voxliso/reading_pipeline.dart';
import 'package:voxliso/reading_vote.dart';
import 'package:voxliso/spell_fixer.dart';
import 'package:voxliso/word_learner.dart';

import 'bench/corpus.dart';
import 'bench/noise.dart';

const List<String> benchLanguages = ['fr', 'en', 'de', 'es', 'it', 'pt'];
const List<String> situations = ['off', 'base', 'film1', 'film10'];

WordList _dict(String lang) => WordList.fromWords(const LineSplitter()
    .convert(utf8.decode(gzip.decode(File('assets/dict/$lang.txt.gz').readAsBytesSync()))));

BaseLanguageModel? _base(String lang) {
  final f = File('assets/lm/$lang.txt.gz');
  if (!f.existsSync()) return null;
  return BaseLanguageModel.parse(utf8.decode(gzip.decode(f.readAsBytesSync())));
}

/// Mots d'un texte pour la comparaison : minuscules, ponctuation des bords retirée.
List<String> _tokens(String text) => [
      for (final t in text.toLowerCase().split(RegExp(r'\s+')))
        if (t.replaceAll(_edge, '').isNotEmpty) t.replaceAll(_edge, ''),
    ];
final RegExp _edge = RegExp(r"^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$", unicode: true);

/// Mots justes : (référence - substitutions - suppressions - insertions) / référence.
({int correct, int total}) wordScore(String reference, String result) {
  final a = _tokens(reference), b = _tokens(result);
  final d = List.generate(a.length + 1, (i) => List<int>.filled(b.length + 1, 0));
  for (var i = 0; i <= a.length; i++) {
    d[i][0] = i;
  }
  for (var j = 0; j <= b.length; j++) {
    d[0][j] = j;
  }
  for (var i = 1; i <= a.length; i++) {
    for (var j = 1; j <= b.length; j++) {
      final sub = d[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
      final del = d[i - 1][j] + 1, ins = d[i][j - 1] + 1;
      d[i][j] = sub < del ? (sub < ins ? sub : ins) : (del < ins ? del : ins);
    }
  }
  final errors = d[a.length][b.length];
  return (correct: (a.length - errors).clamp(0, a.length), total: a.length);
}

/// Un film passé dans la chaîne de VoxLiso ; renvoie les mots justes / total.
({int correct, int total}) runFilm(
  String lang,
  int film, {
  required WordList dict,
  required WordLearner? learner,
  required bool learn,
  PhraseBook? phrases,
}) {
  final noise = CameraNoise(lang.codeUnitAt(0) * 31 + lang.codeUnitAt(1) * 7 + film);
  var correct = 0, total = 0;
  var time = DateTime(2026, 12, 1, 20).add(Duration(hours: film));
  for (final reference in BenchCorpus.film(lang, film)) {
    time = time.add(const Duration(seconds: 6));
    final raw = noise.readings(reference);
    final readings = [for (var i = 0; i < raw.length; i++) OcrReading(raw[i], frame: i)];
    final context = learner?.contextFor(lang);
    final voted = readings.length == 1 ? raw.first : ReadingVote.combine(readings, dict: dict, context: context);
    if (learn && learner != null) learner.observe(lang, voted, dict: dict, readings: readings, now: time);
    final out = correctSegments([voted], lang: lang, dict: dict, learner: learner, phrases: phrases);
    final s = wordScore(reference, out.segments.join(' '));
    correct += s.correct;
    total += s.total;
  }
  return (correct: correct, total: total);
}

/// Pourcentage de mots justes d'une langue dans une situation.
double benchmark(String lang, String situation) {
  final dict = _dict(lang);
  if (situation == 'off') {
    final r = runFilm(lang, BenchCorpus.testFilm, dict: dict, learner: null, learn: false);
    return 100 * r.correct / r.total;
  }
  final base = _base(lang);
  final learner = WordLearner()..bind(lang, dict);
  if (base != null) learner.setBase(lang, base);
  final phrases = PhraseBook.build(lang, base: base);
  final films = situation == 'film1' ? 1 : (situation == 'film10' ? 10 : 0);
  for (var f = 0; f < films; f++) {
    runFilm(lang, f, dict: dict, learner: learner, learn: true, phrases: phrases);
  }
  final r = runFilm(lang, BenchCorpus.testFilm,
      dict: dict, learner: learner, learn: films > 0, phrases: phrases);
  return 100 * r.correct / r.total;
}

void main() {
  test('comptage des mots justes', () {
    expect(wordScore('Je ne sais pas.', 'je ne sais pas'), (correct: 4, total: 4));
    expect(wordScore('Je ne sais pas.', 'Je ne sait pas.'), (correct: 3, total: 4));
    expect(wordScore("Aujourd'hui, c'est moi.", "Aujour d'hui, c'est moi."), (correct: 1, total: 3));
  });

  test('bruit de caméra : même graine, mêmes lectures', () {
    final a = CameraNoise(7), b = CameraNoise(7);
    final film = BenchCorpus.film('fr', 0);
    expect([for (final t in film) a.damage(t)], [for (final t in film) b.damage(t)]);
    expect(film.length, 50);
    expect(BenchCorpus.film('fr', 0), film); // toujours le même film
  });

  test('banc d\'essai de l\'IA : pourcentage de mots justes', () {
    final results = <String, Map<String, double>>{};
    for (final lang in benchLanguages) {
      results[lang] = {for (final s in situations) s: benchmark(lang, s)};
    }
    final mean = {
      for (final s in situations)
        s: results.values.map((r) => r[s]!).reduce((a, b) => a + b) / results.length,
    };
    final rows = StringBuffer('langue   ${situations.map((s) => s.padLeft(7)).join()}\n');
    for (final e in results.entries) {
      rows.writeln('${e.key.padRight(9)}${situations.map((s) => e.value[s]!.toStringAsFixed(1).padLeft(7)).join()}');
    }
    rows.writeln('moyenne  ${situations.map((s) => mean[s]!.toStringAsFixed(1).padLeft(7)).join()}');
    // ignore: avoid_print
    print('Banc d\'essai de l\'IA (% de mots justes)\n$rows');
    Directory('build').createSync(recursive: true);
    File('build/benchmark.json').writeAsStringSync(jsonEncode({
      'version': Platform.environment['APP_VERSION'] ?? '',
      'date': DateTime.now().toUtc().toIso8601String(),
      'situations': situations,
      'languages': results,
      'mean': mean,
    }));
    // Garde-fous : des chiffres plausibles (les reculs sont signalés par report.py).
    for (final r in results.values) {
      for (final v in r.values) {
        expect(v, inInclusiveRange(30, 100));
      }
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
