// Fusionne des listes de mots exportées par plusieurs téléphones
// (« Réglages > Exporter mes mots ») : c'est ce que fera plus tard un serveur.
//
//   dart run tool/merge_word_packs.dart liste1.json liste2.json … -o commune.json [--min 2]
//
// Un mot est gardé s'il a été appris sur au moins --min téléphones différents
// (2 par défaut) et si moins de la moitié autant l'ont rejeté. Le résultat
// s'importe comme une liste ordinaire (« Importer des mots »).
import 'dart:io';

import '../lib/word_pack.dart';

void main(List<String> args) {
  final inputs = <String>[];
  var output = 'voxliso-mots-commune.json';
  var minSources = 2;
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if ((a == '-o' || a == '--out') && i + 1 < args.length) {
      output = args[++i];
    } else if (a == '--min' && i + 1 < args.length) {
      minSources = int.tryParse(args[++i]) ?? minSources;
    } else {
      inputs.add(a);
    }
  }
  if (inputs.isEmpty) {
    stderr.writeln('Usage : dart run tool/merge_word_packs.dart a.json b.json … -o commune.json [--min 2]');
    exitCode = 64;
    return;
  }
  final packs = <WordPack>[];
  for (final path in inputs) {
    try {
      packs.add(WordPack.parse(File(path).readAsStringSync()));
    } on FormatException catch (e) {
      stderr.writeln('$path ignoré : ${e.message}');
    }
  }
  final now = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final merged = WordPack.merge(packs,
      minSources: minSources, created: '${now.year}-${two(now.month)}-${two(now.day)}');
  File(output).writeAsStringSync(merged.encode());
  stdout.writeln('${packs.length} liste(s), ${merged.sources} téléphone(s) : '
      '${merged.wordCount} mot(s) et ${merged.fixCount} erreur(s) gardés -> $output');
}
