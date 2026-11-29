// Fusionne des listes de mots de plusieurs téléphones : fichiers exportés
// (« Réglages > Exporter mes mots ») ou ce que renvoie le relais. C'est la
// règle de la liste commune (shared/mots-communs.json), appliquée chaque nuit
// par la tâche GitHub « Liste commune des mots ».
//
//   dart run tool/merge_word_packs.dart a.json b.json … -o commune.json [--min 3] [--previous ancienne.json]
//
// Un mot est gardé s'il a été appris sur au moins --min téléphones différents
// (2 par défaut) et si moins de la moitié autant l'ont rejeté. Avec
// --previous, rien n'est écrit si la liste n'a pas changé (date mise à part).
// Ce script n'utilise pas Flutter : il tourne avec Dart seul.
import 'dart:io';

import '../lib/word_pack.dart';

void main(List<String> args) {
  final inputs = <String>[];
  var output = 'voxliso-mots-commune.json';
  String? previous;
  var minSources = 2;
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if ((a == '-o' || a == '--out') && i + 1 < args.length) {
      output = args[++i];
    } else if (a == '--min' && i + 1 < args.length) {
      minSources = int.tryParse(args[++i]) ?? minSources;
    } else if (a == '--previous' && i + 1 < args.length) {
      previous = args[++i];
    } else {
      inputs.add(a);
    }
  }
  if (inputs.isEmpty) {
    stderr.writeln('Usage : dart run tool/merge_word_packs.dart a.json b.json … -o commune.json '
        '[--min 3] [--previous ancienne.json]');
    exitCode = 64;
    return;
  }
  final packs = <WordPack>[];
  for (final path in inputs) {
    try {
      packs.addAll(WordPack.parseMany(File(path).readAsStringSync()));
    } on FormatException catch (e) {
      stderr.writeln('$path ignoré : ${e.message}');
    }
  }
  final now = DateTime.now().toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  final merged = WordPack.merge(packs,
      minSources: minSources, created: '${now.year}-${two(now.month)}-${two(now.day)}');
  final summary = '${packs.length} liste(s), ${merged.sources} téléphone(s) : '
      '${merged.wordCount} mot(s) et ${merged.fixCount} erreur(s) gardés';
  if (previous != null && File(previous).existsSync()) {
    try {
      final old = WordPack.parse(File(previous).readAsStringSync());
      if (old.sameContent(merged)) {
        stdout.writeln('$summary : liste inchangée');
        return;
      }
      stdout.writeln('Avant : ${old.wordCount} mot(s) et ${old.fixCount} erreur(s)');
    } on FormatException {
      // ancienne liste illisible : remplacée
    }
  }
  File(output).writeAsStringSync('${merged.encode()}\n');
  stdout.writeln('$summary -> $output');
}
