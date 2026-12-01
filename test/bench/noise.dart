import 'dart:math';

/// Lectures abîmées comme le fait la caméra (banc d'essai, 01/12/2026).
///
/// Pour chaque mot, avec la probabilité [wordError] : une confusion de la
/// reconnaissance de texte (« m » lu « rn », « d » lu « cl », « l » lu « 1 »…),
/// un accent perdu, une lettre perdue ou en trop, un mot coupé en deux ou
/// collé au suivant. Chaque sous-titre est lu sur 1, 2 ou 3 images, abîmées
/// chacune à sa façon (graine fixe : le banc d'essai donne toujours le même
/// résultat pour le même code).
class CameraNoise {
  CameraNoise(int seed, {this.wordError = 0.12}) : _r = Random(seed);

  final Random _r;
  final double wordError;

  static const List<List<String>> _confusions = [
    ['m', 'rn'], ['d', 'cl'], ['w', 'vv'], ['h', 'li'], ['u', 'ii'], ['l', '1'], ['i', 'l'],
    ['e', 'c'], ['o', '0'], ['n', 'ri'], ['t', 'f'], ['l', 'I'],
  ];

  static const Map<String, String> _accents = {
    'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'à': 'a', 'â': 'a', 'á': 'a', 'ã': 'a', 'ç': 'c',
    'î': 'i', 'í': 'i', 'ï': 'i', 'ô': 'o', 'ó': 'o', 'õ': 'o', 'ù': 'u', 'û': 'u', 'ú': 'u',
    'ü': 'u', 'ö': 'o', 'ä': 'a', 'ñ': 'n', 'ß': 'B', 'É': 'E', 'È': 'E', 'À': 'A', 'Ç': 'C',
  };

  /// Lectures d'un sous-titre : 40 % une seule image, 40 % deux, 20 % trois.
  List<String> readings(String text) {
    final x = _r.nextDouble();
    final n = x < 0.4 ? 1 : (x < 0.8 ? 2 : 3);
    return [for (var i = 0; i < n; i++) damage(text)];
  }

  /// Une lecture abîmée de [text].
  String damage(String text) {
    final words = text.split(' ');
    final out = <String>[];
    for (var i = 0; i < words.length; i++) {
      var w = words[i];
      if (_r.nextDouble() >= wordError || w.isEmpty) {
        out.add(w);
        continue;
      }
      final kind = _r.nextDouble();
      if (kind < 0.40) {
        w = _confuse(w);
      } else if (kind < 0.65) {
        w = _dropAccent(w);
      } else if (kind < 0.75) {
        w = _dropLetter(w);
      } else if (kind < 0.85) {
        w = _extraLetter(w);
      } else if (kind < 0.95) {
        w = _split(w);
      } else if (i + 1 < words.length) {
        out.add(w + words[++i]); // collé au mot suivant
        continue;
      }
      out.add(w);
    }
    return out.join(' ');
  }

  String _confuse(String w) {
    final options = [for (final c in _confusions) if (w.contains(c[0])) c];
    if (options.isEmpty) return _dropAccent(w);
    final c = options[_r.nextInt(options.length)];
    final at = w.indexOf(c[0], _r.nextInt(w.length));
    final i = at < 0 ? w.indexOf(c[0]) : at;
    return w.substring(0, i) + c[1] + w.substring(i + c[0].length);
  }

  String _dropAccent(String w) {
    final idx = [for (var i = 0; i < w.length; i++) if (_accents.containsKey(w[i])) i];
    if (idx.isEmpty) return w;
    final i = idx[_r.nextInt(idx.length)];
    return w.substring(0, i) + _accents[w[i]]! + w.substring(i + 1);
  }

  static final RegExp _letter = RegExp(r'\p{L}', unicode: true);

  List<int> _letters(String w) => [for (var i = 0; i < w.length; i++) if (_letter.hasMatch(w[i])) i];

  String _dropLetter(String w) {
    final idx = _letters(w);
    if (idx.length < 4) return w;
    final i = idx[1 + _r.nextInt(idx.length - 2)];
    return w.substring(0, i) + w.substring(i + 1);
  }

  String _extraLetter(String w) {
    final idx = _letters(w);
    if (idx.length < 3) return w;
    final i = idx[1 + _r.nextInt(idx.length - 2)];
    return w.substring(0, i + 1) + w[i] + w.substring(i + 1);
  }

  String _split(String w) {
    final idx = _letters(w);
    if (idx.length < 6) return w;
    final i = idx[2 + _r.nextInt(idx.length - 4)];
    return '${w.substring(0, i)} ${w.substring(i)}';
  }
}
