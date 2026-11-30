import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter/services.dart' show rootBundle;

import 'text_tools.dart';

/// Base de départ du modèle de langue (30/11/2026 : « renforcer le modèle
/// d'apprentissage de l'IA pour la fluidité des dialogues », choix « phrases
/// plus justes »).
///
/// Les suites de 2 et 3 mots les plus courantes de la langue, fournies avec
/// l'application (`assets/lm/<langue>.txt.gz`, fabriquées par
/// `tool/lm/build_base_lm.py` à partir des listes Google Books n-gram, CC BY 3.0) :
/// le vote et la correction s'en servent dès le premier film, avant que
/// VoxLiso ait appris les suites propres aux films regardés. Seulement pour le
/// français, l'anglais, l'allemand, l'espagnol et l'italien.
class BaseLanguageModel {
  BaseLanguageModel._(this.pairs, this.triples);

  /// Langues qui ont une base de départ.
  static const Set<String> languages = {'fr', 'en', 'de', 'es', 'it'};

  /// « mot|mot » ou « mot|mot|mot » (formes simplifiées) -> force de 1 à 3.
  final Map<String, int> pairs;
  final Map<String, int> triples;

  /// Lit le fichier : une suite par ligne, « mot mot<TAB>force ».
  static BaseLanguageModel parse(String text) {
    final pairs = <String, int>{}, triples = <String, int>{};
    for (final line in const LineSplitter().convert(text)) {
      final tab = line.lastIndexOf('\t');
      if (tab <= 0) continue;
      final strength = int.tryParse(line.substring(tab + 1)) ?? 1;
      final words = [
        for (final w in line.substring(0, tab).split(' '))
          if (w.isNotEmpty) normalizeForCompare(w),
      ];
      if (words.any((w) => w.isEmpty)) continue;
      final key = words.join('|');
      final target = words.length == 2 ? pairs : (words.length == 3 ? triples : null);
      if (target == null) continue;
      final s = strength.clamp(1, 3);
      if ((target[key] ?? 0) < s) target[key] = s;
    }
    return BaseLanguageModel._(pairs, triples);
  }

  static final Map<String, Future<BaseLanguageModel?>> _cache = {};

  /// Charge (une fois) la base d'une langue ; null si elle n'en a pas.
  static Future<BaseLanguageModel?> load(String lang) {
    if (!languages.contains(lang)) return Future.value(null);
    return _cache.putIfAbsent(lang, () async {
      try {
        final data = await rootBundle.load('assets/lm/$lang.txt.gz');
        return parse(utf8.decode(gzip.decode(data.buffer.asUint8List())));
      } catch (_) {
        return null;
      }
    });
  }
}
