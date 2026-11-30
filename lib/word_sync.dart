import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'word_learner.dart';
import 'word_pack.dart';

/// Mots partagés automatiquement, sans fichier à manipuler (29/11/2026 :
/// « mettre en relation exportation et importation directement dans le dépôt
/// GitHub »).
///
/// - **Recevoir** ([WordSyncStore.useSharedWords], activé) : une fois par jour,
///   la liste commune `shared/mots-communs.json` est téléchargée depuis le dépôt
///   GitHub public et importée ([WordLearner.importPack] : mots « à confirmer »).
///   Elle n'est réimportée que si elle a changé (empreinte SHA-256).
/// - **Partager** ([WordSyncStore.shareWordsOnline], **désactivé** par défaut,
///   accord demandé) : une fois par jour au plus, si ce qui est sûr a changé (ou
///   tous les 7 jours), la liste du téléphone ([WordLearner.toPack] : mots
///   confirmés, erreurs actives, mots rejetés, identifiant anonyme) est envoyée
///   au relais (`relay/`). L'adresse du relais vient de `shared/config.json`
///   dans le dépôt, qui peut aussi suspendre tous les envois (`"upload": false`)
///   sans mettre l'application à jour. Désactiver le partage efface la liste
///   du téléphone sur le relais ([deleteRemote]).
///
/// Aucune clé dans l'application : le dépôt est public, et le relais n'accepte
/// que des listes qu'il revérifie.
class WordSync {
  WordSync({
    required this.store,
    required this.learner,
    this.appVersion = '',
    HttpCall? http,
    this.onLearnedChanged,
  }) : _http = http ?? _defaultHttp;

  static const String sharedUrl =
      'https://raw.githubusercontent.com/sairus95/VoxLiso/main/shared/mots-communs.json';
  static const String configUrl =
      'https://raw.githubusercontent.com/sairus95/VoxLiso/main/shared/config.json';

  /// Au plus une synchronisation toutes les 20 h (sauf « Synchroniser maintenant »).
  static const Duration interval = Duration(hours: 20);

  /// Liste du téléphone renvoyée même sans changement (le relais oublie après 400 jours).
  static const Duration resend = Duration(days: 7);

  final WordSyncStore store;
  final WordLearner learner;
  final String appVersion;
  final HttpCall _http;

  /// Appelé quand des mots ont été ajoutés (pour enregistrer l'apprentissage).
  final void Function()? onLearnedChanged;

  bool _running = false;

  /// Dernier bilan (affiché dans les réglages).
  SyncReport? last;

  Future<SyncReport> run({bool force = false, DateTime? now}) async {
    if (_running) return const SyncReport(message: 'Synchronisation déjà en cours.');
    if (!store.learnWords || !learner.enabled) {
      return const SyncReport(message: 'Apprentissage des mots désactivé.');
    }
    final time = now ?? DateTime.now();
    final lastAt = DateTime.fromMillisecondsSinceEpoch(store.wordsSyncAt);
    if (!force && time.difference(lastAt) < interval) {
      return last ?? const SyncReport(message: 'Déjà synchronisé aujourd\'hui.');
    }
    _running = true;
    store.wordsSyncAt = time.millisecondsSinceEpoch;
    var imported = 0, fixes = 0;
    var uploaded = false;
    final notes = <String>[];
    try {
      if (store.useSharedWords) {
        try {
          final res = await _http('GET', Uri.parse(sharedUrl));
          if (res.status == 200) {
            final hash = sha256.convert(utf8.encode(res.body)).toString();
            if (hash != store.sharedWordsHash) {
              final pack = WordPack.parse(res.body);
              final r = learner.importPack(pack, now: time);
              imported = r.words;
              fixes = r.fixes;
              store.sharedWordsHash = hash;
              store.sharedWordsCount = pack.wordCount;
              if (r.words + r.fixes > 0) onLearnedChanged?.call();
            }
          } else {
            notes.add('liste commune indisponible (${res.status})');
          }
        } on FormatException catch (e) {
          notes.add(e.message);
        }
      }
      if (store.shareWordsOnline) {
        final config = await _config();
        if (config == null) {
          notes.add('partage pas encore disponible');
        } else {
          uploaded = await _upload(config, time, notes);
        }
      } else if (store.wordsUploadHash.isNotEmpty) {
        await deleteRemote(); // partage arrêté sans réseau : effacement réessayé
      }
    } catch (e) {
      notes.add('pas de réseau');
    } finally {
      _running = false;
    }
    final parts = <String>[
      if (imported > 0) '$imported mot(s) reçu(s)',
      if (fixes > 0) '$fixes erreur(s) de lecture reçue(s)',
      if (uploaded) 'vos mots ont été partagés',
      ...notes,
    ];
    return last = SyncReport(
      imported: imported,
      fixes: fixes,
      uploaded: uploaded,
      message: parts.isEmpty ? 'À jour.' : '${parts.join(', ')}.',
    );
  }

  /// Efface la liste de ce téléphone sur le relais (partage désactivé).
  Future<bool> deleteRemote() async {
    try {
      final config = await _config(requireUpload: false);
      if (config == null) return false;
      final res = await _http('DELETE', config.relay.resolve('/v1/packs'),
          body: jsonEncode({'source': store.shareId}));
      if (res.status == 200) {
        store.wordsUploadHash = '';
        store.wordsUploadAt = 0;
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<bool> _upload(_Config config, DateTime time, List<String> notes) async {
    final pack = learner.toPack(source: store.shareId, app: appVersion, now: time);
    final key = sha256.convert(utf8.encode(jsonEncode(pack.toJson()..remove('created')))).toString();
    final lastAt = DateTime.fromMillisecondsSinceEpoch(store.wordsUploadAt);
    final changed = key != store.wordsUploadHash;
    if (!changed && time.difference(lastAt) < resend) return false;
    // Rien de sûr à partager, et rien d'envoyé avant : inutile d'écrire au relais.
    if (pack.isEmpty && store.wordsUploadHash.isEmpty) return false;
    final res = await _http('POST', config.relay.resolve('/v1/packs'), body: pack.encode());
    if (res.status == 200) {
      store.wordsUploadHash = key;
      store.wordsUploadAt = time.millisecondsSinceEpoch;
      return true;
    }
    if (res.status == 429) {
      store.wordsUploadAt = time.millisecondsSinceEpoch;
    } else {
      notes.add('partage refusé (${res.status})');
    }
    return false;
  }

  /// Adresse du relais (`shared/config.json`) ; null s'il n'est pas en ligne
  /// ou si les envois sont suspendus.
  Future<_Config?> _config({bool requireUpload = true}) async {
    final res = await _http('GET', Uri.parse(configUrl));
    if (res.status != 200) return null;
    try {
      final data = jsonDecode(res.body);
      if (data is! Map<String, dynamic> || data['format'] != 'voxliso-shared-config') return null;
      final relay = Uri.tryParse(data['relay'] is String ? data['relay'] as String : '');
      if (relay == null || relay.scheme != 'https' || relay.host.isEmpty) return null;
      if (requireUpload && data['upload'] != true) return null;
      return _Config(relay);
    } on FormatException {
      return null;
    }
  }

  static Future<HttpResult> _defaultHttp(String method, Uri url, {String? body}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.openUrl(method, url).timeout(const Duration(seconds: 15));
      req.headers.set(HttpHeaders.userAgentHeader, 'VoxLiso');
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(body));
      }
      final res = await req.close().timeout(const Duration(seconds: 20));
      final text = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 30));
      return (status: res.statusCode, body: text);
    } finally {
      client.close(force: true);
    }
  }
}

/// Texte de la demande d'accord pour « Partager mes mots appris » (au premier
/// lancement et dans les réglages).
const String kShareWordsTitle = 'Partager vos mots appris ?';
const String kShareWordsExplanation =
    'Pour que VoxLiso reconnaisse mieux les noms des personnages et les mots des séries, '
    'les téléphones peuvent mettre en commun ce qu\'ils ont appris.\n\n'
    'Ce qui est envoyé, une fois par jour au plus : les mots confirmés (noms des '
    'personnages, des lieux…), les erreurs de lecture retenues et les mots que vous '
    'avez oubliés, avec un identifiant tiré au hasard, sans lien avec vous ni avec '
    'votre téléphone.\n\n'
    'Jamais envoyé : les phrases des sous-titres, les suites de mots, les images, '
    'votre nom, votre compte ou votre adresse IP (qui n\'est pas gardée).\n\n'
    'Votre liste n\'est jamais publiée seule : seuls les mots appris sur au moins '
    '3 téléphones entrent dans la liste commune. Vous pourrez changer d\'avis à tout '
    'moment dans les Réglages : vos mots envoyés seront alors effacés.';

/// Faut-il poser la question du partage ? Une seule fois (premier lancement, ou
/// première ouverture après la mise à jour), si l'apprentissage est en service
/// et que le partage n'est pas déjà accepté.
bool shouldAskShareWords({required bool asked, required bool learnWords, required bool sharing}) =>
    !asked && learnWords && !sharing;

typedef HttpResult = ({int status, String body});
typedef HttpCall = Future<HttpResult> Function(String method, Uri url, {String? body});

class _Config {
  const _Config(this.relay);
  final Uri relay;
}

/// Bilan d'une synchronisation.
class SyncReport {
  const SyncReport({this.imported = 0, this.fixes = 0, this.uploaded = false, required this.message});
  final int imported, fixes;
  final bool uploaded;
  final String message;
}

/// Ce que la synchronisation lit et retient (les réglages de l'application).
abstract class WordSyncStore {
  bool get learnWords;
  bool get useSharedWords;
  bool get shareWordsOnline;
  String get shareId;

  String get sharedWordsHash;
  set sharedWordsHash(String v);
  int get sharedWordsCount;
  set sharedWordsCount(int v);
  int get wordsSyncAt;
  set wordsSyncAt(int v);
  String get wordsUploadHash;
  set wordsUploadHash(String v);
  int get wordsUploadAt;
  set wordsUploadAt(int v);
}
