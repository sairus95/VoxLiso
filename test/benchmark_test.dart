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
//
// Diagnostic (02/12/2026) : pour « IA coupée » et « après 10 films », chaque
// mot encore faux est rangé selon le dégât que la caméra lui a fait (lettres
// confondues, accent perdu, mot coupé…) ou « aucun dégât » si c'est la
// correction qui l'a abîmé ; avec des exemples (benchmark/erreurs.md).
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

/// Alignement mot à mot (même distance que [wordScore]) : pour chaque mot de
/// [a], ce qui a été dit à sa place (vide si supprimé) et s'il est juste. Un
/// mot en trop dans [b] rend faux le mot de [a] qui le précède.
List<({bool ok, String said})> alignWords(List<String> a, List<String> b) {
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
  final said = List<List<String>>.generate(a.length, (_) => []);
  final ok = List<bool>.filled(a.length, true);
  var i = a.length, j = b.length;
  // En cas d'égalité : mot juste, puis mot en trop (rattaché au mot de [a]
  // qui précède), puis mot remplacé, puis mot supprimé.
  while (i > 0 || j > 0) {
    if (i > 0 && j > 0 && a[i - 1] == b[j - 1] && d[i][j] == d[i - 1][j - 1]) {
      said[i - 1].insert(0, b[j - 1]);
      i--;
      j--;
    } else if (j > 0 && d[i][j] == d[i][j - 1] + 1) {
      if (a.isNotEmpty) {
        final k = i > 0 ? i - 1 : 0;
        said[k].insert(0, b[j - 1]);
        ok[k] = false;
      }
      j--;
    } else if (i > 0 && j > 0 && d[i][j] == d[i - 1][j - 1] + 1) {
      said[i - 1].insert(0, b[j - 1]);
      ok[i - 1] = false;
      i--;
      j--;
    } else {
      ok[i - 1] = false;
      i--;
    }
  }
  return [for (var k = 0; k < a.length; k++) (ok: ok[k], said: said[k].join(' '))];
}

/// Mots encore faux, par type de dégât (toutes langues d'une situation).
class Diagnosis {
  static const String none = 'aucun dégât';
  static const int maxExamples = 4;

  /// langue -> type -> nombre.
  final Map<String, Map<String, int>> damaged = {}, wrong = {}, wrongWithClean = {};
  final Map<String, List<Map<String, String>>> examples = {};

  void _add(Map<String, Map<String, int>> m, String lang, String kind) {
    final l = m.putIfAbsent(lang, () => {});
    l[kind] = (l[kind] ?? 0) + 1;
  }

  /// Un sous-titre : [tags] (une table par lecture) et le résultat dit.
  void record(String lang, String reference, List<Map<int, Damage>> tags, String result) {
    final words = reference.split(' ');
    final index = <int>[]; // jeton de comparaison -> mot de la référence
    for (var k = 0; k < words.length; k++) {
      if (_tokens(words[k]).isNotEmpty) index.add(k);
    }
    final a = [for (final k in index) _tokens(words[k]).first];
    final aligned = alignWords(a, _tokens(result));
    for (var t = 0; t < a.length; t++) {
      final k = index[t];
      final hits = [for (final m in tags) if (m[k] != null) m[k]!];
      final kind = hits.isEmpty ? none : hits.first.kind;
      if (hits.isNotEmpty) _add(damaged, lang, kind);
      if (aligned[t].ok) continue;
      _add(wrong, lang, kind);
      if (hits.isNotEmpty && hits.length < tags.length) _add(wrongWithClean, lang, kind);
      final ex = examples.putIfAbsent(lang, () => []);
      if (ex.where((e) => e['kind'] == kind).length < maxExamples) {
        ex.add({
          'kind': kind,
          'ref': a[t],
          'read': hits.isEmpty ? a[t] : hits.first.form,
          'said': aligned[t].said,
          'readings': '${tags.length}',
        });
      }
    }
  }

  Map<String, dynamic> toJson() =>
      {'damaged': damaged, 'wrong': wrong, 'wrongWithClean': wrongWithClean, 'examples': examples};
}

/// Un film passé dans la chaîne de VoxLiso ; renvoie les mots justes / total.
({int correct, int total}) runFilm(
  String lang,
  int film, {
  required WordList dict,
  required WordLearner? learner,
  required bool learn,
  PhraseBook? phrases,
  Diagnosis? diagnosis,
}) {
  final noise = CameraNoise(lang.codeUnitAt(0) * 31 + lang.codeUnitAt(1) * 7 + film);
  var correct = 0, total = 0;
  var time = DateTime(2026, 12, 1, 20).add(Duration(hours: film));
  for (final reference in BenchCorpus.film(lang, film)) {
    time = time.add(const Duration(seconds: 6));
    final damaged = noise.tagged(reference);
    final raw = damaged.texts;
    final readings = [for (var i = 0; i < raw.length; i++) OcrReading(raw[i], frame: i)];
    final context = learner?.contextFor(lang);
    final voted = readings.length == 1 ? raw.first : ReadingVote.combine(readings, dict: dict, context: context);
    if (learn && learner != null) learner.observe(lang, voted, dict: dict, readings: readings, now: time);
    final out = correctSegments([voted], lang: lang, dict: dict, learner: learner, phrases: phrases);
    final said = out.segments.join(' ');
    diagnosis?.record(lang, reference, damaged.tags, said);
    final s = wordScore(reference, said);
    correct += s.correct;
    total += s.total;
  }
  return (correct: correct, total: total);
}

/// Pourcentage de mots justes d'une langue dans une situation.
double benchmark(String lang, String situation, {Diagnosis? diagnosis}) {
  final dict = _dict(lang);
  if (situation == 'off') {
    final r = runFilm(lang, BenchCorpus.testFilm, dict: dict, learner: null, learn: false, diagnosis: diagnosis);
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
      dict: dict, learner: learner, learn: films > 0, phrases: phrases, diagnosis: diagnosis);
  return 100 * r.correct / r.total;
}

void main() {
  test('comptage des mots justes', () {
    expect(wordScore('Je ne sais pas.', 'je ne sais pas'), (correct: 4, total: 4));
    expect(wordScore('Je ne sais pas.', 'Je ne sait pas.'), (correct: 3, total: 4));
    expect(wordScore("Aujourd'hui, c'est moi.", "Aujour d'hui, c'est moi."), (correct: 1, total: 3));
  });

  test('alignement mot à mot du diagnostic', () {
    expect(alignWords(['je', 'rentre', 'à', 'la', 'maison'], ['je', 'rentre', 'à', 'la', 'mai', 'son']),
        [
          (ok: true, said: 'je'),
          (ok: true, said: 'rentre'),
          (ok: true, said: 'à'),
          (ok: true, said: 'la'),
          (ok: false, said: 'mai son'),
        ]);
    expect(alignWords(['va', 'à', 'la', 'maison'], ['va', 'àla', 'maison']), [
      (ok: true, said: 'va'),
      (ok: false, said: ''),
      (ok: false, said: 'àla'),
      (ok: true, said: 'maison'),
    ]);
    final d = Diagnosis();
    d.record('fr', 'Je rentre à la maison.', [
      {4: (kind: kSplit, form: 'mai son.')},
      {},
    ], 'Je rentre à la mai son.');
    expect(d.damaged['fr'], {kSplit: 1});
    expect(d.wrong['fr'], {kSplit: 1});
    expect(d.wrongWithClean['fr'], {kSplit: 1});
    expect(d.examples['fr']!.single['said'], 'mai son');
  });

  test('bruit de caméra : même graine, mêmes lectures', () {
    final a = CameraNoise(7), b = CameraNoise(7);
    final film = BenchCorpus.film('fr', 0);
    expect([for (final t in film) a.damage(t)], [for (final t in film) b.damage(t)]);
    expect(film.length, 50);
    expect(BenchCorpus.film('fr', 0), film); // toujours le même film
    // Les dégâts notés sont bien ceux des lectures.
    final c = CameraNoise(11);
    var seen = 0;
    for (final t in film) {
      final r = c.tagged(t);
      for (var i = 0; i < r.texts.length; i++) {
        if (r.tags[i].isEmpty) expect(r.texts[i], t);
        for (final e in r.tags[i].entries) {
          expect(r.texts[i], contains(e.value.form));
          seen++;
        }
      }
    }
    expect(seen, greaterThan(10));
  });

  test('banc d\'essai de l\'IA : pourcentage de mots justes', () {
    final results = <String, Map<String, double>>{};
    final diagnosis = {'off': Diagnosis(), 'film10': Diagnosis()};
    for (final lang in benchLanguages) {
      results[lang] = {for (final s in situations) s: benchmark(lang, s, diagnosis: diagnosis[s])};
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
      'diagnosis': {for (final e in diagnosis.entries) e.key: e.value.toJson()},
    }));
    // Garde-fous : des chiffres plausibles (les reculs sont signalés par report.py).
    for (final r in results.values) {
      for (final v in r.values) {
        expect(v, inInclusiveRange(30, 100));
      }
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
