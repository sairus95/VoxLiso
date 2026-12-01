import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Bouton « Mal lu » (01/12/2026, choisi parmi les façons d'évaluer l'IA) :
/// quand l'utilisateur entend une erreur, un toucher (bouton de l'écran de
/// lecture ou de la notification) note le **dernier sous-titre dit** avec tout
/// ce qui permet de comprendre l'erreur :
///
/// - le texte dit et le texte lu avant corrections ;
/// - les lectures brutes de ML Kit ;
/// - les corrections faites (erreurs apprises, bouts de phrase, correction
///   mot par mot) ;
/// - en mode caméra, une **image de la zone des sous-titres** (PNG en niveaux
///   de gris) : pour une personne non-voyante, c'est ce qui permet à un proche
///   (ou au développeur) de voir ce qui était vraiment écrit.
///
/// Rien n'est envoyé tout seul : les signalements restent sur le téléphone et
/// peuvent être envoyés à la main (Réglages > « Envoyer les signalements »).
/// Ils donnent aussi le **taux d'erreur** : signalements ÷ sous-titres dits.
class MisreadReport {
  MisreadReport({
    required this.time,
    required this.lang,
    required this.mode,
    required this.said,
    required this.read,
    this.readings = const [],
    this.changes = const [],
    this.image,
    this.app = '',
  });

  final DateTime time;
  final String lang;

  /// « camera » ou « screen ».
  final String mode;

  /// Texte dit par la voix.
  final String said;

  /// Texte retenu par le vote, avant les corrections.
  final String read;

  /// Lectures brutes (une par image ou par lecture renforcée).
  final List<String> readings;

  /// Corrections faites, une par ligne (« bout de phrase : qne → que »).
  final List<String> changes;

  /// Nom du fichier PNG de la zone des sous-titres (dans le dossier des signalements).
  final String? image;
  final String app;

  Map<String, dynamic> toJson() => {
        'time': time.toIso8601String(),
        'lang': lang,
        'mode': mode,
        'said': said,
        'read': read,
        'readings': readings,
        'changes': changes,
        if (image != null) 'image': image,
        'app': app,
      };

  static MisreadReport? fromJson(Object? j) {
    if (j is! Map<String, dynamic>) return null;
    final time = DateTime.tryParse(j['time'] as String? ?? '');
    if (time == null) return null;
    List<String> strings(Object? v) => [if (v is List) for (final x in v) if (x is String) x];
    return MisreadReport(
      time: time,
      lang: j['lang'] as String? ?? '',
      mode: j['mode'] as String? ?? '',
      said: j['said'] as String? ?? '',
      read: j['read'] as String? ?? '',
      readings: strings(j['readings']),
      changes: strings(j['changes']),
      image: j['image'] as String?,
      app: j['app'] as String? ?? '',
    );
  }
}

/// Signalements gardés sur le téléphone (200 au plus) et sous-titres dits par jour.
class MisreadLog {
  MisreadLog(this.dir);

  /// Dossier des signalements (fichier `misread.json` et images).
  final Directory dir;

  static const int maxReports = 200;

  /// Jours gardés pour le compte des sous-titres dits.
  static const int keepDays = 60;

  final List<MisreadReport> reports = [];

  /// Jour (« 2026-12-01 ») -> sous-titres dits.
  final Map<String, int> said = {};

  static String dayOf(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    final d = t.toLocal();
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }

  File get _file => File('${dir.path}/misread.json');

  /// Relit les signalements ; un fichier illisible donne une liste vide.
  static Future<MisreadLog> open(Directory dir) async {
    final log = MisreadLog(dir);
    try {
      if (await log._file.exists()) log._read(await log._file.readAsString());
    } catch (_) {}
    return log;
  }

  void _read(String text) {
    final data = jsonDecode(text);
    if (data is! Map<String, dynamic>) return;
    for (final r in data['reports'] as List? ?? const []) {
      final m = MisreadReport.fromJson(r);
      if (m != null) reports.add(m);
    }
    (data['said'] as Map<String, dynamic>? ?? const {}).forEach((k, v) {
      if (v is int) said[k] = v;
    });
  }

  String encode() => jsonEncode({
        'format': 'voxliso-misread',
        'version': 1,
        'reports': [for (final r in reports) r.toJson()],
        'said': said,
      });

  Future<void> save() async {
    await dir.create(recursive: true);
    await _file.writeAsString(encode());
  }

  /// Un sous-titre de plus a été dit.
  void countSaid(DateTime t) {
    final day = dayOf(t);
    said[day] = (said[day] ?? 0) + 1;
    if (said.length > keepDays) {
      final days = said.keys.toList()..sort();
      for (final d in days.take(said.length - keepDays)) {
        said.remove(d);
      }
    }
  }

  /// Ajoute un signalement (et son image), oublie les plus anciens au-delà de [maxReports].
  Future<void> add(MisreadReport r, {Uint8List? png}) async {
    if (png != null && r.image != null) {
      await dir.create(recursive: true);
      await File('${dir.path}/${r.image}').writeAsBytes(png);
    }
    reports.add(r);
    while (reports.length > maxReports) {
      final old = reports.removeAt(0);
      if (old.image != null) {
        try {
          await File('${dir.path}/${old.image}').delete();
        } catch (_) {}
      }
    }
    await save();
  }

  /// Taux d'erreur sur les [days] derniers jours : (signalements, sous-titres dits).
  (int, int) rate({int days = 7, DateTime? now}) {
    final today = DateTime.parse('${dayOf(now ?? DateTime.now())}T00:00:00');
    final first = today.subtract(Duration(days: days - 1));
    var n = 0;
    said.forEach((day, count) {
      final d = DateTime.tryParse('${day}T00:00:00');
      if (d != null && !d.isBefore(first)) n += count;
    });
    final reported = reports.where((r) {
      final d = DateTime.parse('${dayOf(r.time)}T00:00:00');
      return !d.isBefore(first);
    }).length;
    return (reported, n);
  }

  /// Fichiers à envoyer : le JSON des signalements et leurs images.
  List<File> filesToSend() => [
        _file,
        for (final r in reports)
          if (r.image != null) File('${dir.path}/${r.image}'),
      ];

  Future<void> clear() async {
    for (final r in reports) {
      if (r.image == null) continue;
      try {
        await File('${dir.path}/${r.image}').delete();
      } catch (_) {}
    }
    reports.clear();
    await save();
  }
}

/// Différences mot à mot entre deux textes, pour [MisreadReport.changes] :
/// « étape : avant → après » pour chaque mot changé (ou le texte entier si
/// le nombre de mots a changé).
List<String> describeChanges(String label, String before, String after) {
  if (before == after) return const [];
  final a = before.split(RegExp(r'\s+')), b = after.split(RegExp(r'\s+'));
  if (a.length != b.length) return ['$label : $before → $after'];
  return [
    for (var i = 0; i < a.length; i++)
      if (a[i] != b[i]) '$label : ${a[i]} → ${b[i]}',
  ];
}

/// Image PNG en niveaux de gris (8 bits), sans bibliothèque.
Uint8List encodeGrayPng(int width, int height, Uint8List pixels) {
  final raw = BytesBuilder(copy: false);
  for (var y = 0; y < height; y++) {
    raw.addByte(0); // pas de filtre
    raw.add(Uint8List.sublistView(pixels, y * width, (y + 1) * width));
  }
  final out = BytesBuilder(copy: false)..add(const [137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, List<int> data) {
    final head = ascii.encode(type);
    final len = ByteData(4)..setUint32(0, data.length);
    out.add(len.buffer.asUint8List());
    final body = Uint8List(head.length + data.length)
      ..setRange(0, 4, head)
      ..setRange(4, 4 + data.length, data);
    out.add(body);
    final crc = ByteData(4)..setUint32(0, _crc32(body));
    out.add(crc.buffer.asUint8List());
  }

  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8) // 8 bits
    ..setUint8(9, 0) // niveaux de gris
    ..setUint8(10, 0)
    ..setUint8(11, 0)
    ..setUint8(12, 0);
  chunk('IHDR', ihdr.buffer.asUint8List());
  chunk('IDAT', ZLibCodec(level: 6).encode(raw.takeBytes()));
  chunk('IEND', const []);
  return out.takeBytes();
}

final List<int> _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int _crc32(List<int> data) {
  var c = 0xFFFFFFFF;
  for (final b in data) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}
