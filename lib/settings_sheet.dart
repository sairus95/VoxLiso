import 'dart:convert';
import 'dart:io' show File, Platform;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import 'languages.dart';
import 'plus_screen.dart';
import 'premium.dart';
import 'settings.dart';
import 'system_bridge.dart';
import 'translator.dart';
import 'updater.dart';
import 'version.dart';
import 'voices.dart';
import 'word_learner.dart';
import 'word_pack.dart';
import 'word_sync.dart';
import 'misread.dart';
import 'ai_stats.dart';
import 'ai_stats_screen.dart';

class SettingsSheet extends StatefulWidget {
  const SettingsSheet({
    super.key,
    required this.settings,
    required this.voice,
    required this.voiceMissing,
    required this.catalog,
    required this.translator,
    required this.primaryVoice,
    required this.secondVoice,
    required this.onVoiceChanged,
    required this.onEngineChanged,
    required this.onInstallVoices,
    required this.onPreviewVoice,
    required this.onResetZone,
    required this.onTutorial,
    required this.onCheckUpdate,
    required this.onUpdate,
    this.update,
    this.learner,
    this.onLearnedChanged,
    this.wordSync,
    this.misread,
    this.aiStats,
    this.onSpeak,
  });

  final AppSettings settings;

  /// Langue de la voix utilisée en ce moment (choisie ou détectée).
  final SubtitleLanguage voice;
  final bool voiceMissing;
  final VoiceCatalog catalog;
  final SubtitleTranslator translator;

  /// Voix réellement utilisées pour une langue (choix ou automatique).
  final TtsVoice? Function(String lang) primaryVoice;
  final ({TtsVoice? voice, double pitch}) Function(String lang) secondVoice;

  final Future<void> Function() onVoiceChanged;

  /// Android : changement de moteur de voix (recharge la liste des voix).
  final Future<void> Function(String engine) onEngineChanged;

  /// Android : ouvre l'écran de téléchargement de voix du téléphone.
  final Future<bool> Function() onInstallVoices;

  /// Fait entendre une phrase d'exemple avec une voix et une hauteur.
  final void Function(String lang, TtsVoice? voice, double pitch) onPreviewVoice;
  final VoidCallback onResetZone;
  final VoidCallback onTutorial;

  /// Nouvelle version déjà trouvée (vérification au démarrage), ou null.
  final UpdateInfo? update;

  /// Recherche une nouvelle version : message à afficher et version trouvée.
  final Future<UpdateCheck> Function() onCheckUpdate;

  /// Télécharge et installe la version trouvée.
  final void Function(UpdateInfo info) onUpdate;

  /// Mots appris sur les films (pour les voir ou les oublier), et à appeler
  /// quand on en a oublié (pour enregistrer).
  final WordLearner? learner;
  final VoidCallback? onLearnedChanged;

  /// Liste commune (dépôt GitHub) et partage des mots appris.
  final WordSync? wordSync;

  /// Signalements « Mal lu » (taux d'erreur, liste, envoi).
  final MisreadLog? misread;

  /// Évolution de l'IA (films mesurés) et voix pour en écouter le résumé.
  final AiStats? aiStats;
  final void Function(String text)? onSpeak;

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  AppSettings get s => widget.settings;
  late final TextEditingController _deepl = TextEditingController(text: widget.settings.deeplKey);
  late final TextEditingController _azureKey = TextEditingController(text: widget.settings.azureKey);
  late final TextEditingController _azureRegion =
      TextEditingController(text: widget.settings.azureRegion);
  bool _testing = false;
  String? _testResult;
  bool _testingAzure = false;
  String? _azureResult;
  bool _checkingUpdate = false;
  String? _updateResult;
  late UpdateInfo? _update = widget.update;

  @override
  void dispose() {
    Premium.instance.removeListener(_onPremium);
    widget.translator.onChange = null;
    _deepl.dispose();
    _azureKey.dispose();
    _azureRegion.dispose();
    super.dispose();
  }

  /// Ce qui a été appris, avec « Voir les mots » et « Tout oublier ».
  Widget _learnedRow(WordLearner learner) {
    final words = learner.wordCount(), fixes = learner.fixCountOf();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text(words == 0 && fixes == 0
              ? 'Rien d\'appris pour l\'instant.'
              : '$words mot(s) appris, $fixes erreur(s) de lecture retenue(s).'),
          if (words > 0)
            TextButton(onPressed: () => _showLearned(learner), child: const Text('Voir les mots')),
          if (words > 0 || fixes > 0 || learner.pairCount() > 0)
            TextButton(onPressed: () => _forgetAll(learner), child: const Text('Tout oublier')),
          // Partager avec un autre téléphone (fichier envoyé par e-mail, message…).
          if (words > 0 || fixes > 0)
            Builder(
              builder: (ctx) => TextButton.icon(
                onPressed: () => _exportWords(learner, ctx),
                icon: const Icon(Icons.ios_share),
                label: const Text('Exporter mes mots'),
              ),
            ),
          TextButton.icon(
            onPressed: () => _importWords(learner),
            icon: const Icon(Icons.file_open_outlined),
            label: const Text('Importer des mots'),
          ),
        ],
      ),
    );
  }

  Future<void> _showLearned(WordLearner learner) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text('Mots appris'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                const Text('Touchez la croix pour oublier un mot mal appris : il ne sera plus appris. '
                    '« ? » : mot encore à confirmer.'),
                for (final lang in learner.languages) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 4),
                    child: Text(languageFor(lang).label,
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final w in learner.wordsOf(lang))
                        InputChip(
                          label: Text(learner.isConfirmed(lang, w) ? w : '$w ?'),
                          deleteButtonTooltipMessage: 'Oublier « $w »',
                          onDeleted: () {
                            learner.forget(lang, w);
                            widget.onLearnedChanged?.call();
                            setDialog(() {});
                          },
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer')),
          ],
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _message(String title, String text) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );

  bool _syncing = false;

  /// « Mal lu » : taux d'erreur sur 7 jours, signalements, envoi, effacement.
  List<Widget> _misreadSection(MisreadLog log) {
    final (reported, said) = log.rate();
    String percent(int a, int b) => b == 0 ? '' : ' (${(a * 100 / b).toStringAsFixed(1).replaceAll('.', ',')} %)';
    final summary = said == 0 && reported == 0
        ? 'Aucun sous-titre lu ces 7 derniers jours.'
        : 'Ces 7 derniers jours : $reported signalement(s) pour $said sous-titre(s) lu(s)'
            '${percent(reported, said)}.';
    return [
      const Divider(),
      Text('Lectures signalées (« Mal lu »)', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 4),
      const Text('Pendant la lecture, touchez « Mal lu » (sur l\'écran ou dans la notification) '
          'quand vous entendez une erreur : le dernier sous-titre dit est noté, avec ce que '
          'VoxLiso a lu, ses corrections et, en mode caméra, une image de l\'écran pour voir '
          'ce qui était vraiment écrit. L\'apprentissage en tient compte. Rien n\'est envoyé '
          'sans vous.'),
      const SizedBox(height: 4),
      Text(summary),
      Wrap(
        spacing: 8,
        children: [
          if (log.reports.isNotEmpty)
            TextButton(onPressed: () => _showMisreads(log), child: const Text('Voir les signalements')),
          if (log.reports.isNotEmpty)
            Builder(
              builder: (ctx) => TextButton.icon(
                onPressed: () => _sendMisreads(log, ctx),
                icon: const Icon(Icons.ios_share),
                label: const Text('Envoyer les signalements'),
              ),
            ),
          if (log.reports.isNotEmpty)
            TextButton(onPressed: () => _clearMisreads(log), child: const Text('Effacer')),
        ],
      ),
    ];
  }

  Future<void> _showMisreads(MisreadLog log) async {
    String two(int n) => n.toString().padLeft(2, '0');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Signalements « Mal lu »'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final r in log.reports.reversed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${two(r.time.day)}/${two(r.time.month)} à ${r.time.hour} h ${two(r.time.minute)}'
                          ' · ${languageFor(r.lang).label}',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text('Dit : « ${r.said} »'),
                      if (r.read != r.said) Text('Lu avant corrections : « ${r.read} »'),
                      for (final c in r.changes) Text('Correction : $c'),
                      if (r.image != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Image.file(
                            File('${log.dir.path}/${r.image}'),
                            semanticLabel: 'Image de l\'écran au moment de la lecture',
                            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer'))],
      ),
    );
  }

  Future<void> _sendMisreads(MisreadLog log, BuildContext button) async {
    await log.save();
    final files = [for (final f in log.filesToSend()) if (f.existsSync()) XFile(f.path)];
    if (files.isEmpty) return;
    final box = button.findRenderObject() as RenderBox?;
    final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    try {
      await SharePlus.instance.share(ShareParams(
        files: files,
        subject: 'VoxLiso : lectures signalées',
        text: '${log.reports.length} sous-titre(s) signalé(s) « Mal lu » dans VoxLiso '
            '(fichier misread.json et images de l\'écran).',
        sharePositionOrigin: origin,
      ));
    } catch (e) {
      await _message('Envoi impossible', 'Les signalements n\'ont pas pu être partagés ($e).');
    }
  }

  Future<void> _clearMisreads(MisreadLog log) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Effacer les signalements ?'),
        content: const Text('Les sous-titres signalés et leurs images seront effacés du téléphone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Effacer')),
        ],
      ),
    );
    if (ok != true) return;
    await log.clear();
    if (mounted) setState(() {});
  }

  /// Recevoir la liste commune, partager ses mots, synchroniser.
  List<Widget> _sharedWords(WordSync sync) {
    final count = s.sharedWordsCount;
    final lastAt = s.wordsSyncAt == 0 ? null : DateTime.fromMillisecondsSinceEpoch(s.wordsSyncAt);
    String two(int n) => n.toString().padLeft(2, '0');
    final when = lastAt == null
        ? 'jamais synchronisé'
        : 'dernière synchronisation le ${two(lastAt.day)}/${two(lastAt.month)} à ${lastAt.hour} h ${two(lastAt.minute)}';
    return [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Recevoir les mots des autres utilisateurs'),
        subtitle: const Text(
            'Une fois par jour, VoxLiso télécharge la liste commune : les mots appris sur '
            'au moins 3 téléphones. Ils arrivent « à confirmer » et sont oubliés si vos '
            'propres lectures les contredisent.'),
        value: s.useSharedWords,
        onChanged: (v) {
          setState(() => s.useSharedWords = v);
          if (v) _syncNow(sync);
        },
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Partager mes mots appris (anonyme)'),
        subtitle: const Text(
            'Une fois par jour, envoie vos mots confirmés et vos erreurs de lecture retenues, '
            'avec un identifiant tiré au hasard. Jamais de phrase ni de suite de mots. Seuls '
            'les mots appris sur au moins 3 téléphones sont publiés. Désactiver efface vos mots envoyés.'),
        value: s.shareWordsOnline,
        onChanged: (v) => v ? _enableSharing(sync) : _disableSharing(sync),
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text('Liste commune : $count mot(s), $when.'
                '${sync.last == null ? '' : '\n${sync.last!.message}'}'),
            TextButton.icon(
              onPressed: _syncing ? null : () => _syncNow(sync),
              icon: _syncing
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.sync),
              label: const Text('Synchroniser maintenant'),
            ),
          ],
        ),
      ),
    ];
  }

  Future<void> _syncNow(WordSync sync) async {
    setState(() => _syncing = true);
    await sync.run(force: true);
    if (mounted) setState(() => _syncing = false);
  }

  /// Accord explicite avant le premier envoi.
  Future<void> _enableSharing(WordSync sync) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(kShareWordsTitle),
        content: const SingleChildScrollView(child: Text(kShareWordsExplanation)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Non merci')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Partager')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    s.shareWordsAsked = true;
    setState(() => s.shareWordsOnline = true);
    await _syncNow(sync);
  }

  Future<void> _disableSharing(WordSync sync) async {
    setState(() => s.shareWordsOnline = false);
    final deleted = await sync.deleteRemote();
    if (!mounted) return;
    await _message(
        'Partage arrêté',
        deleted
            ? 'Vos mots envoyés ont été effacés du relais.'
            : 'Plus rien ne sera envoyé. Vos mots déjà envoyés n\'ont pas pu être effacés '
                'maintenant (pas de réseau ?) : ils le seront à la prochaine connexion.');
  }

  /// Envoie les mots sûrs (confirmés) dans un fichier, par la feuille de partage du téléphone.
  Future<void> _exportWords(WordLearner learner, BuildContext button) async {
    final pack = learner.toPack(source: s.shareId, app: kAppVersion);
    if (pack.wordCount == 0 && pack.fixCount == 0) {
      await _message(
          'Rien à exporter pour l\'instant',
          'Seuls les mots confirmés (revus plusieurs fois sans hésitation) et les erreurs '
              'de lecture retenues sont exportés. Les mots marqués « ? » sont encore à confirmer.');
      return;
    }
    final box = button.findRenderObject() as RenderBox?;
    final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    try {
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(utf8.encode(pack.encode()), mimeType: 'application/json')],
        fileNameOverrides: ['voxliso-mots-${pack.created}.json'],
        subject: 'Mots appris par VoxLiso',
        text: '${pack.wordCount} mot(s) et ${pack.fixCount} erreur(s) de lecture appris par VoxLiso. '
            'Pour les ajouter : VoxLiso > Réglages > Importer des mots, puis choisir ce fichier.',
        sharePositionOrigin: origin,
      ));
    } catch (e) {
      await _message('Partage impossible', 'Le fichier n\'a pas pu être partagé ($e).');
    }
  }

  /// Ajoute les mots d'un fichier exporté par un autre téléphone (après confirmation).
  Future<void> _importWords(WordLearner learner) async {
    WordPack pack;
    try {
      final file = await FilePicker.pickFile(dialogTitle: 'Liste de mots VoxLiso');
      if (file == null) return; // annulé
      final bytes = await file.readAsBytes();
      if (bytes.length > WordPack.maxBytes) {
        throw const FormatException('Fichier trop gros pour une liste de mots.');
      }
      pack = WordPack.parse(utf8.decode(bytes, allowMalformed: true));
    } on FormatException catch (e) {
      await _message('Import impossible', e.message);
      return;
    } catch (e) {
      await _message('Import impossible', 'Le fichier n\'a pas pu être lu ($e).');
      return;
    }
    if (!mounted) return;
    if (pack.wordCount == 0 && pack.fixCount == 0) {
      await _message('Liste vide', 'Ce fichier ne contient aucun mot à ajouter.');
      return;
    }
    final langs = [for (final code in pack.langs.keys) languageFor(code).label].join(', ');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Importer ces mots ?'),
        content: Text('${pack.wordCount} mot(s) et ${pack.fixCount} erreur(s) de lecture'
            '${langs.isEmpty ? '' : ' ($langs)'}'
            '${pack.sources > 1 ? ', venant de ${pack.sources} téléphones' : ''}.\n\n'
            'Ils arrivent « à confirmer » : VoxLiso les reconnaît tout de suite, et les '
            'oublie tout seul si ses propres lectures les contredisent. Les mots que vous '
            'avez oubliés ici ne sont pas ajoutés.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Importer')),
        ],
      ),
    );
    if (ok != true) return;
    final r = learner.importPack(pack);
    widget.onLearnedChanged?.call();
    if (mounted) setState(() {});
    await _message(
        'Mots importés',
        '${r.words} mot(s) ajouté(s), ${r.fixes} erreur(s) de lecture ajoutée(s)'
            '${r.skipped == 0 ? '' : ', ${r.skipped} déjà connu(s) ou écarté(s)'}.');
  }

  Future<void> _forgetAll(WordLearner learner) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tout oublier ?'),
        content: const Text(
            'Les mots appris, les erreurs de lecture retenues et les suites de mots seront '
            'effacés. VoxLiso recommencera à apprendre.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Tout oublier')),
        ],
      ),
    );
    if (ok != true) return;
    learner.clear();
    s.resetShareId(); // les prochaines listes ne pourront pas être reliées aux anciennes
    widget.onLearnedChanged?.call();
    if (mounted) setState(() {});
  }

  void _onPremium() {
    if (mounted) setState(() {});
  }

  Future<void> _testDeepl() async {
    s.deeplKey = _deepl.text;
    widget.translator.deeplKey = s.effectiveDeeplKey;
    setState(() {
      _testing = true;
      _testResult = null;
    });
    final r = await widget.translator
        .testOnline('DeepL', s.translateTo.isEmpty ? 'fr' : s.translateTo);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testResult = r != null
          ? 'DeepL fonctionne : « $r »'
          : (widget.translator.deeplError ?? 'DeepL ne répond pas.');
    });
  }

  void _applyAzure() {
    s.azureKey = _azureKey.text;
    s.azureRegion = _azureRegion.text;
    widget.translator
      ..azureKey = s.effectiveAzureKey
      ..azureRegion = s.effectiveAzureRegion;
  }

  Future<void> _testAzure() async {
    _applyAzure();
    setState(() {
      _testingAzure = true;
      _azureResult = null;
    });
    final r = await widget.translator
        .testOnline('Azure', s.translateTo.isEmpty ? 'fr' : s.translateTo);
    if (!mounted) return;
    setState(() {
      _testingAzure = false;
      _azureResult = r != null
          ? 'Azure fonctionne : « $r »'
          : (widget.translator.azureError ?? 'Azure ne répond pas.');
    });
  }
  late String _voiceLang = widget.voice.code;
  List<TtsEngine> _engines = const [];
  bool _switchingEngine = false;

  @override
  void initState() {
    super.initState();
    Premium.instance.addListener(_onPremium);
    SystemBridge.ttsEngines().then((e) {
      if (mounted) setState(() => _engines = e);
    });
    widget.translator.onChange = () {
      if (mounted) setState(() {});
    };
    widget.translator
        .refresh()
        .then((_) => widget.translator.refreshLanguages([for (final l in _heardLanguages) l.code]))
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Réglages', style: theme.textTheme.titleLarge),
            const SizedBox(height: 16),
            if (kStoreBuild) ...[
              ..._plusSection(theme),
              const Divider(height: 32),
            ],
            ..._accessibilitySection(theme),
            const Divider(height: 32),
            ..._languagesSection(theme),
            const Divider(height: 32),
            ..._voiceSection(theme),
            const Divider(height: 32),
            // Traduction désactivée pour l'instant (kTranslationEnabled).
            if (kTranslationEnabled) ...[
              ..._translationSection(theme),
              const Divider(height: 32),
            ],
            ..._readingSection(theme),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------- VoxLiso Plus

  List<Widget> _plusSection(ThemeData theme) {
    final unlocked = Premium.instance.unlocked;
    return [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(unlocked ? Icons.verified : Icons.lock_open, color: theme.colorScheme.primary),
        title: const Text('VoxLiso Plus'),
        subtitle: Text(unlocked
            ? 'Activé : ${_plusFeatures()}.'
            : '${_plusFeatures(capital: true)}. Achat unique, sans abonnement.'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openPlusScreen(context),
      ),
    ];
  }

  // ---------------------------------------------------------------- langues

  /// Langues qu'on entend : lues telles quelles, et langues de traduction.
  List<SubtitleLanguage> get _heardLanguages {
    final read = s.readLanguages;
    return [
      for (final l in kLanguages)
        if (read.contains(l.code) ||
            (kTranslationEnabled && (l.code == s.translateTo || l.code == s.autoTranslateTo)) ||
            l.code == widget.voice.code)
          l,
    ];
  }

  List<Widget> _languagesSection(ThemeData theme) {
    final read = s.readLanguages;
    final script = s.ocrScript;
    return [
      Text('Langues des sous-titres', style: theme.textTheme.titleMedium),
      const SizedBox(height: 4),
      Text(
        'Sur l\'écran principal, « Auto » reconnaît la langue de chaque sous-titre et le lit '
        'dans sa langue ; l\'autre bouton lit tout dans la langue du téléphone (celle des '
        'réglages d\'Android ou de l\'iPhone).',
        style: theme.textTheme.bodySmall,
      ),
      // Langues lues telles quelles : utile seulement avec la traduction.
      if (kTranslationEnabled) ...[
        const SizedBox(height: 8),
        Text(
          'Cochez les langues à entendre telles quelles. En mode Auto, un sous-titre dans une '
          'autre langue est traduit (voir « Traduction »).',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final l in kLanguages)
            FilterChip(
              label: Text(l.label),
              selected: read.contains(l.code),
              onSelected: (on) => setState(() {
                final next = [
                  for (final x in kLanguages)
                    if (x.code == l.code ? on : read.contains(x.code)) x.code,
                ];
                if (next.isNotEmpty) s.readLanguages = next; // au moins une langue
              }),
            ),
        ]),
      ],
      const SizedBox(height: 12),
      DropdownButtonFormField<SubtitleScript>(
        key: ValueKey('script-${script.name}'),
        initialValue: script,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Écriture des sous-titres'),
        items: [
          for (final sc in SubtitleScript.values)
            DropdownMenuItem(
              value: sc,
              child: Text(switch (sc) {
                SubtitleScript.latin => 'Latine (français, anglais, polonais…)',
                SubtitleScript.chinese => 'Chinoise (中文)',
                SubtitleScript.japanese => 'Japonaise (日本語)',
                SubtitleScript.korean => 'Coréenne (한국어)',
              }),
            ),
        ],
        onChanged: (v) => setState(() => s.ocrScript = v ?? SubtitleScript.latin),
      ),
      const SizedBox(height: 4),
      Text(
        'Choisie toute seule si le téléphone est en chinois, japonais ou coréen. Ces '
        'écritures lisent aussi l\'alphabet latin : choisissez-en une ici pour des '
        'sous-titres en chinois, japonais ou coréen en mode Auto.',
        style: theme.textTheme.bodySmall,
      ),
    ];
  }

  /// Réglage réservé à VoxLiso Plus : cadenas, ouvre l'écran Plus.
  Widget _lockedRow(ThemeData theme, PlusFeature f) => ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(f.title),
        subtitle: Text('Avec VoxLiso Plus : ${f.description[0].toLowerCase()}${f.description.substring(1)}'),
        trailing: Icon(Icons.lock_outline, color: theme.colorScheme.primary),
        onTap: () => openPlusScreen(context, reason: f),
      );

  String _plusFeatures({bool capital = false}) {
    final list = [
      if (kTranslationEnabled) 'traduction',
      'choix des voix',
      'écran noir pendant la lecture',
      if (Platform.isAndroid) 'lecture de l\'écran du téléphone',
      'repérage automatique',
      'lecture renforcée',
      'historique',
      'sous-titres en haut de l\'image',
    ];
    final text = '${list.sublist(0, list.length - 1).join(', ')} et ${list.last}';
    return capital ? '${text[0].toUpperCase()}${text.substring(1)}' : text;
  }

  // --------------------------------------------------------- accessibilité

  List<Widget> _accessibilitySection(ThemeData theme) => [
        Text('Accessibilité', style: theme.textTheme.titleMedium),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Mode grands boutons'),
          subtitle: const Text(
              'Pour les personnes qui voient mal : textes et boutons agrandis, bouton '
              '« Répéter », boutons pour déplacer la zone sans glisser, annonces vocales '
              'et vibration à chaque sous-titre. Ces boutons apparaissent aussi avec '
              'TalkBack ou VoiceOver.'),
          value: s.largeMode,
          onChanged: (v) => setState(() => s.largeMode = v),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: widget.onTutorial,
            icon: const Icon(Icons.school_outlined),
            label: const Text('Revoir le tutoriel'),
          ),
        ),
      ];

  // ------------------------------------------------------------------ voix

  List<Widget> _voiceSection(ThemeData theme) {
    final lang = languageFor(_voiceLang);
    final voices = widget.catalog.voicesFor(_voiceLang);
    final labels = widget.catalog.labelsFor(_voiceLang);
    final chosen = s.voiceFor(_voiceLang);
    final chosen2 = s.voice2For(_voiceLang);
    TtsVoice? byKey(String k) => voices.where((v) => v.key == k).firstOrNull;

    List<DropdownMenuItem<String>> items(String autoLabel) => [
          DropdownMenuItem(value: 'auto', child: Text(autoLabel, overflow: TextOverflow.ellipsis)),
          for (final v in voices)
            DropdownMenuItem(
              value: v.key,
              child: Text(labels[v.key] ?? v.name, overflow: TextOverflow.ellipsis),
            ),
        ];

    String current(TtsVoice? v) =>
        v != null && voices.any((x) => x.key == v.key) ? v.key : 'auto';

    final pitch2 = s.pitch2For(_voiceLang);
    // Version boutique sans VoxLiso Plus : la voix automatique du téléphone, et une
    // ligne cadenas à la place des choix (voix, moteur, hauteur, voix par personnage).
    final voicesLocked = !Premium.instance.has(PlusFeature.voices);
    return [
      Text('Voix', style: theme.textTheme.titleMedium),
      const SizedBox(height: 8),
      if (voicesLocked)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Choix des voix'),
          subtitle: const Text('Avec VoxLiso Plus : choisir la voix de chaque langue, le '
              'moteur de voix et la hauteur, et une autre voix pour chaque personnage. '
              'Sans Plus, VoxLiso prend la voix la plus naturelle du téléphone.'),
          trailing: Icon(Icons.lock_outline, color: theme.colorScheme.primary),
          onTap: () => openPlusScreen(context, reason: PlusFeature.voices),
        ),
      if (!voicesLocked && Platform.isAndroid && _engines.length > 1) ...[
        DropdownButtonFormField<String>(
          initialValue: _engines.any((e) => e.name == s.ttsEngine) ? s.ttsEngine : '',
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Moteur de voix'),
          items: [
            const DropdownMenuItem(value: '', child: Text('Celui du téléphone')),
            for (final e in _engines)
              DropdownMenuItem(value: e.name, child: Text(e.label, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: _switchingEngine
              ? null
              : (v) async {
                  setState(() => _switchingEngine = true);
                  await widget.onEngineChanged(v ?? '');
                  if (mounted) setState(() => _switchingEngine = false);
                },
        ),
        if (_switchingEngine)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: LinearProgressIndicator(),
          ),
        const SizedBox(height: 4),
        Text(
          'Chaque moteur a ses propres voix (Google, Samsung…). Changez de moteur pour en '
          'découvrir d\'autres.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
      ],
      if (!voicesLocked)
        Wrap(spacing: 8, children: [
          for (final l in _heardLanguages)
            ChoiceChip(
              label: Text(l.label),
              selected: _voiceLang == l.code,
              onSelected: (_) => setState(() => _voiceLang = l.code),
            ),
        ]),
      const SizedBox(height: 12),
      if (voices.isEmpty)
        Text(
          'Aucune voix ${lang.label} trouvée sur ce téléphone. ${_installHint()}',
          style: TextStyle(color: theme.colorScheme.error),
        )
      else if (!voicesLocked) ...[
        Text(
          '${voices.length} voix ${lang.label} sur ce téléphone'
          '${voices.where((v) => v.networkRequired).isNotEmpty ? ' (dont ${voices.where((v) => v.networkRequired).length} en ligne, très naturelles)' : ''}.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 4),
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              key: ValueKey('v1-$_voiceLang-${current(chosen)}'),
              initialValue: current(chosen),
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Voix principale'),
              items: items('Automatique (la plus naturelle)'),
              onChanged: (k) => setState(
                () => s.setVoiceFor(_voiceLang, k == null || k == 'auto' ? null : byKey(k)),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Écouter',
            icon: const Icon(Icons.play_circle_outline),
            onPressed: () => widget.onPreviewVoice(
                _voiceLang, widget.primaryVoice(_voiceLang), s.pitchFor(_voiceLang)),
          ),
        ]),
        _pitchSlider(
          theme,
          label: 'Hauteur',
          value: s.pitchFor(_voiceLang),
          onChanged: (v) => setState(() => s.setPitchFor(_voiceLang, v)),
          onPreview: () => widget.onPreviewVoice(
              _voiceLang, widget.primaryVoice(_voiceLang), s.pitchFor(_voiceLang)),
        ),
        if (s.dialogueVoices) ...[
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('v2-$_voiceLang-${current(chosen2)}'),
                initialValue: current(chosen2),
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Voix du 2e personnage'),
                items: items('Automatique (une autre voix)'),
                onChanged: (k) => setState(
                  () => s.setVoice2For(_voiceLang, k == null || k == 'auto' ? null : byKey(k)),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Écouter',
              icon: const Icon(Icons.play_circle_outline),
              onPressed: () {
                final second = widget.secondVoice(_voiceLang);
                widget.onPreviewVoice(_voiceLang, second.voice, second.pitch);
              },
            ),
          ]),
          _pitchSlider(
            theme,
            label: pitch2 == null ? 'Hauteur (automatique)' : 'Hauteur',
            value: widget.secondVoice(_voiceLang).pitch,
            onChanged: (v) => setState(() => s.setPitch2For(_voiceLang, v)),
            onPreview: () {
              final second = widget.secondVoice(_voiceLang);
              widget.onPreviewVoice(_voiceLang, second.voice, second.pitch);
            },
            onReset: pitch2 == null ? null : () => setState(() => s.setPitch2For(_voiceLang, null)),
          ),
        ],
        const SizedBox(height: 6),
        Text(
          Platform.isIOS
              ? 'Pour des voix plus naturelles : Réglages > Accessibilité > Contenu énoncé > '
                  'Voix, puis téléchargez une voix « améliorée » ou « premium ».'
              : "Android n'indique pas si une voix est d'homme ou de femme : écoutez-les "
                  'avec ▶. ${_installHint()}',
          style: theme.textTheme.bodySmall,
        ),
      ],
      if (Platform.isAndroid) ...[
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () async {
              final ok = await widget.onInstallVoices();
              if (!ok && mounted) {
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
                  content: Text(_installHint()),
                ));
              }
            },
            icon: const Icon(Icons.download),
            label: const Text('Installer d\'autres voix'),
          ),
        ),
        Text(
          'Ouvre l\'écran du téléphone pour télécharger des voix (plusieurs voix par langue '
          'chez Google). Revenez ensuite dans les réglages de VoxLiso : la liste se met à jour.',
          style: theme.textTheme.bodySmall,
        ),
      ],
      const SizedBox(height: 12),
      if (!voicesLocked)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Une voix par personnage'),
          subtitle: const Text(
              'Quand deux personnes se parlent, chacune a sa voix (une autre voix, ou la même '
              "plus grave si le téléphone n'en a qu'une). La voix change après un tiret de "
              'dialogue (« - Oui. » / « - Non. ») et pour la réponse à une question, et reste '
              'la même tant que la phrase continue.'),
          value: s.dialogueVoices,
          onChanged: (v) => setState(() => s.dialogueVoices = v),
        ),
      const SizedBox(height: 8),
      Text('Vitesse de la voix : x${s.rate.toStringAsFixed(2)}',
          style: theme.textTheme.titleSmall),
      Slider(
        value: s.rate,
        min: 0.5,
        max: 2.0,
        divisions: 15,
        label: 'x${s.rate.toStringAsFixed(2)}',
        onChanged: (v) => setState(() => s.rate = v),
        onChangeEnd: (_) => widget.onVoiceChanged(),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Vitesse automatique'),
        subtitle: const Text(
            'La voix accélère un peu (+40 %, jusqu\'à +80 % si elle décroche) quand les sous-titres défilent vite, '
            'pour ne pas prendre de retard, puis revient à la vitesse choisie.'),
        value: s.autoRate,
        onChanged: (v) => setState(() => s.autoRate = v),
      ),
      if (widget.voiceMissing)
        Text(
          'Voix ${widget.voice.label} absente. ${_installHint()}',
          style: TextStyle(color: theme.colorScheme.error),
        ),
    ];
  }

  Widget _pitchSlider(
    ThemeData theme, {
    required String label,
    required double value,
    required ValueChanged<double> onChanged,
    required VoidCallback onPreview,
    VoidCallback? onReset,
  }) {
    final v = value.clamp(0.6, 1.5).toDouble();
    final word = v < 0.9 ? 'grave' : (v > 1.1 ? 'aiguë' : 'normale');
    return Row(children: [
      SizedBox(
        width: 110,
        child: Text('$label : $word', style: theme.textTheme.bodySmall),
      ),
      Expanded(
        child: Slider(
          value: v,
          min: 0.6,
          max: 1.5,
          divisions: 18,
          label: v.toStringAsFixed(2),
          onChanged: onChanged,
          onChangeEnd: (_) => onPreview(),
        ),
      ),
      if (onReset != null)
        IconButton(
          tooltip: 'Hauteur automatique',
          icon: const Icon(Icons.restart_alt),
          onPressed: onReset,
        ),
    ]);
  }

  String _installHint() => Platform.isIOS
      ? 'Ajoutez des voix : Réglages > Accessibilité > Contenu énoncé > Voix.'
      : 'Ajoutez des voix : Paramètres > Accessibilité > Synthèse vocale > ⚙ du moteur '
          'Google > Installer les données vocales.';

  // ------------------------------------------------------------ traduction

  List<Widget> _translationSection(ThemeData theme) {
    final t = widget.translator;
    final target = s.translateTo;
    if (!Premium.instance.has(PlusFeature.translation)) {
      return [
        Text('Traduction', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        const PlusLockedCard(feature: PlusFeature.translation),
      ];
    }
    return [
      Text('Traduction', style: theme.textTheme.titleMedium),
      const SizedBox(height: 8),
      DropdownButtonFormField<String>(
        initialValue: target,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Lire les sous-titres en'),
        items: [
          const DropdownMenuItem(value: '', child: Text('Langue d\'origine (pas de traduction)')),
          for (final l in kLanguages) DropdownMenuItem(value: l.code, child: Text(l.label)),
        ],
        onChanged: (v) => setState(() => s.translateTo = v ?? ''),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        initialValue: s.autoTranslateTo,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Sous-titres dans une langue non cochée : traduire en',
        ),
        items: [
          for (final l in kLanguages) DropdownMenuItem(value: l.code, child: Text(l.label)),
        ],
        onChanged: (v) => setState(() => s.autoTranslateTo = v ?? 'fr'),
      ),
      const SizedBox(height: 4),
      Text(
        'En mode Auto, un sous-titre dans une langue non cochée dans « Langues des '
        'sous-titres » (ou en slovène, vietnamien, indonésien…) est traduit automatiquement. '
        '${_phoneHint(t)}',
        style: theme.textTheme.bodySmall,
      ),
      if (target.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(
          'Les sous-titres dans une autre langue sont traduits en ${languageFor(target).label} '
          'sur le téléphone. ${_phoneHint(t)}',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        Text(
            t.phoneLabel != null
                ? 'Traducteur du téléphone : langues téléchargées'
                : 'Traduction hors ligne : langues téléchargées',
            style: theme.textTheme.titleSmall),
        for (final l in kLanguages)
          if (_heardLanguages.contains(l) ||
              t.isDownloading(l.code) ||
              (t.knownDownloaded(l.code) ?? false))
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(l.label),
            subtitle: Text(
              l.code == 'en' && t.phoneLabel == 'Firefox'
                  ? 'Toujours disponible (langue de passage)'
                  : t.isDownloading(l.code)
                      ? 'Téléchargement en cours…'
                          '${t.downloadProgress(l.code) != null ? ' ${(t.downloadProgress(l.code)! * 100).round()} %' : ''}'
                      : (t.knownDownloaded(l.code) ?? false)
                          ? 'Téléchargée'
                          : 'Non téléchargée',
            ),
            trailing: t.isDownloading(l.code)
                ? SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, value: t.downloadProgress(l.code)))
                : (t.knownDownloaded(l.code) ?? false)
                    ? Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.check_circle, color: Colors.green),
                        if (t.canDelete && l.code != 'en')
                          IconButton(
                            tooltip: 'Supprimer ${l.label}',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _delete(l.code),
                          ),
                      ])
                    : TextButton(
                        onPressed: () => _download(l.code),
                        child: const Text('Télécharger'),
                      ),
          ),
        if (Platform.isIOS && t.phoneLabel != null)
          Text(
            'Pour supprimer une langue : Réglages de l\'iPhone > Apps > Traduire > Langues téléchargées.',
            style: theme.textTheme.bodySmall,
          ),
        const SizedBox(height: 8),
        // DeepL et Azure : passent en premier s'il y a une clé ; repliés (le
        // traducteur du téléphone prend le relais sans réseau ou quota épuisé).
        Theme(
          data: theme.copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 8),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            initiallyExpanded: _deepl.text.isNotEmpty || _azureKey.text.isNotEmpty,
            title: const Text('Traduction en ligne (facultatif)'),
            subtitle: Text(
              t.phoneLabel != null
                  ? 'Avec une clé, DeepL (puis Azure) traduit en premier : traductions plus '
                      'naturelles. Sans réseau ou une fois le quota épuisé, le traducteur du '
                      'téléphone prend le relais, sans clé ni limite.'
                  : 'Clés DeepL ou Azure : traduction en ligne de meilleure qualité.',
              style: theme.textTheme.bodySmall,
            ),
            children: [
            Text('Traduction en ligne gratuite chaque mois : Microsoft Azure (facultatif)',
                style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              "Avec une clé Microsoft Azure Translator (palier gratuit « F0 » : 2 millions de "
              "caractères par mois, une trentaine de films, renouvelés chaque mois), la "
              "traduction se fait en ligne. À créer sur "
              "portal.azure.com : ressource « Translator », palier F0, région « Global ». "
              "Azure passe après DeepL et avant le traducteur du téléphone. Les "
              "sous-titres sont alors envoyés à Microsoft.",
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _azureKey,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'Clé Azure',
                border: const OutlineInputBorder(),
                helperText: AppSettings.builtInAzureKey.isNotEmpty && _azureKey.text.trim().isEmpty
                    ? 'Clé intégrée à l\'application utilisée. Collez une autre clé pour la remplacer.'
                    : null,
                helperMaxLines: 2,
              ),
              onChanged: (v) => setState(() {
                _applyAzure();
                _azureResult = null;
              }),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _azureRegion,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Région Azure',
                hintText: 'global, westeurope, francecentral…',
                helperText: 'Laissez vide pour une ressource « Global ».',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() {
                _applyAzure();
                _azureResult = null;
              }),
            ),
            const SizedBox(height: 8),
            Row(children: [
              OutlinedButton.icon(
                onPressed: _testingAzure ||
                        (_azureKey.text.trim().isEmpty && AppSettings.builtInAzureKey.isEmpty)
                    ? null
                    : _testAzure,
                icon: _testingAzure
                    ? const SizedBox(
                        width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.check),
                label: const Text('Tester Azure'),
              ),
              const SizedBox(width: 8),
              if (_azureKey.text.isNotEmpty || _azureRegion.text.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() {
                    _azureKey.clear();
                    _azureRegion.clear();
                    _applyAzure();
                    _azureResult = null;
                  }),
                  child: const Text('Effacer'),
                ),
            ]),
            if (_azureResult != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(_azureResult!, style: theme.textTheme.bodySmall),
              ),
            const SizedBox(height: 16),
            Text('Meilleure qualité avec DeepL (facultatif)', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              "Avec une clé DeepL (formule gratuite « API Developer » sur deepl.com/pro-api : "
              "1 million de caractères au total, une quinzaine de films), la traduction se "
              "fait en ligne, en premier : ce sont les traductions les plus naturelles. Les "
              "sous-titres sont alors envoyés à DeepL. Une fois le quota épuisé, ou sans "
              "internet, VoxLiso passe tout seul au traducteur du téléphone (ses langues "
              "se téléchargent en Wi-Fi en attendant).",
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _deepl,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'Clé DeepL',
                hintText: 'xxxxxxxx-xxxx-…:fx',
                border: const OutlineInputBorder(),
                helperText: AppSettings.builtInDeeplKey.isNotEmpty && _deepl.text.trim().isEmpty
                    ? 'Clé intégrée à l\'application utilisée. Collez une autre clé pour la remplacer.'
                    : null,
                helperMaxLines: 2,
              ),
              onChanged: (v) => setState(() {
                s.deeplKey = v;
                widget.translator.deeplKey = s.effectiveDeeplKey;
                _testResult = null;
              }),
            ),
            const SizedBox(height: 8),
            Row(children: [
              OutlinedButton.icon(
                onPressed: _testing ||
                        (_deepl.text.trim().isEmpty && AppSettings.builtInDeeplKey.isEmpty)
                    ? null
                    : _testDeepl,
                icon: _testing
                    ? const SizedBox(
                        width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.check),
                label: const Text('Tester la clé'),
              ),
              const SizedBox(width: 8),
              if (_deepl.text.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() {
                    _deepl.clear();
                    s.deeplKey = '';
                    widget.translator.deeplKey = s.effectiveDeeplKey;
                    _testResult = null;
                  }),
                  child: const Text('Effacer'),
                ),
            ]),
            if (_testResult != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(_testResult!, style: theme.textTheme.bodySmall),
              ),
            ],
          ),
        ),
      ],
    ];
  }

  /// Explication du téléchargement des langues, selon le traducteur.
  String _phoneHint(SubtitleTranslator t) => switch (t.phoneLabel) {
        'Firefox' => 'Traduction sur le téléphone avec le traducteur de Firefox : gratuite, '
            'sans limite et sans internet. Chaque langue se télécharge une fois (environ '
            '35 Mo par sens), toute seule en Wi-Fi au premier besoin ou avec le bouton '
            'ci-dessous. La traduction passe par l\'anglais (allemand → anglais → français).',
        'Apple' => 'Traduction sur l\'iPhone avec le traducteur d\'Apple : gratuite, sans '
            'limite et sans internet. Touchez « Télécharger » ci-dessous : iOS demande '
            'de confirmer le téléchargement de la langue.',
        _ => 'La langue nécessaire se télécharge toute seule en Wi-Fi au premier besoin '
            '(environ 30 Mo). Il faut la langue des sous-titres ET la langue de traduction.',
      };

  Future<void> _delete(String code) async {
    await widget.translator.delete(code);
    if (mounted) setState(() {});
  }

  Future<void> _download(String code) async {
    final future = widget.translator.download(code);
    setState(() {});
    final ok = await future;
    if (!mounted) return;
    setState(() {});
    if (!ok) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
        content: Text('Téléchargement impossible. Vérifiez la connexion internet et réessayez.'),
      ));
    }
  }

  // --------------------------------------------------------------- lecture

  List<Widget> _readingSection(ThemeData theme) => [
        Text('Lecture', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Text('Réactivité', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Rapide')),
              ButtonSegment(value: 1, label: Text('Normale')),
              ButtonSegment(value: 2, label: Text('Stable')),
            ],
            selected: {s.reactivity},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => s.reactivity = v.first),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '« Stable » attend un peu plus avant de lire : moins d\'erreurs si '
          'le téléphone bouge ou si l\'image est floue.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Vue 16:9 (format télé)'),
          subtitle: const Text(
              "Téléphone debout, l'aperçu montre la bande centrale de l'image, au format de "
              "la télé. Désactivé : toute la hauteur de l'image (9:16)."),
          value: s.frame169,
          onChanged: (v) => setState(() => s.frame169 = v),
        ),
        if (!Premium.instance.has(PlusFeature.topSubtitles))
          _lockedRow(theme, PlusFeature.topSubtitles)
        else
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Sous-titres en haut de l\'image'),
          subtitle: const Text(
              'Quand rien n\'est lu dans la zone, VoxLiso lit aussi la même bande de l\'autre '
              'côté de l\'image (cadre en pointillés) : sous-titres placés en haut quand le bas '
              'est pris par un texte, un nom ou un générique. En mode écran : en plein écran.'),
          value: s.topSubtitles,
          onChanged: (v) => setState(() => s.topSubtitles = v),
        ),
        if (Platform.isAndroid)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Bips pour cadrer la télé'),
            subtitle: const Text(
                'Avant la lecture, un bip quand du texte est dans la zone jaune : plus il est '
                'aigu, mieux le texte est lisible. Pour viser la télé sans regarder l\'écran.'),
            value: s.aimBeeps,
            onChanged: (v) => setState(() => s.aimBeeps = v),
          ),
        if (!Premium.instance.has(PlusFeature.enhance))
          _lockedRow(theme, PlusFeature.enhance)
        else
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Lecture renforcée'),
          subtitle: const Text(
              'Pendant la lecture, chaque image est relue une 2e fois sur la zone recadrée, '
              'contrastée et agrandie (sous-titres jaunes ou à contour, télé lointaine, '
              'reflets), et les deux lectures sont comparées mot à mot pour garder la bonne. '
              'Consomme un peu plus de batterie.'),
          value: s.enhance,
          onChanged: (v) => setState(() => s.enhance = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Corriger les erreurs de lecture'),
          subtitle: const Text(
              'Les mots mal lus sont corrigés avec un dictionnaire de la langue avant d\'être '
              'dits. Listes de mots : FrequencyWords (Hermit Dave), corpus OpenSubtitles, '
              'licence CC BY-SA 4.0.'),
          value: s.spellFix,
          onChanged: (v) => setState(() => s.spellFix = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Apprendre les mots des films'),
          subtitle: const Text(
              'Une intelligence artificielle, sur le téléphone, apprend au fil des films : '
              'les mots que VoxLiso lit souvent et sans hésiter mais qui ne sont pas dans le '
              'dictionnaire (noms des personnages, des lieux), les erreurs de lecture qu\'il '
              'corrige souvent, et les suites de mots habituelles. Les sous-titres suivants '
              'sont mieux reconnus. Rien n\'est envoyé.'),
          value: s.learnWords,
          onChanged: (v) => setState(() => s.learnWords = v),
        ),
        if (widget.learner != null && s.learnWords) _learnedRow(widget.learner!),
        if (widget.wordSync != null && s.learnWords) ..._sharedWords(widget.wordSync!),
        if (widget.aiStats != null) ...[
          const Divider(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.insights),
            title: const Text('Évolution de l\'IA'),
            subtitle: const Text('Mots reconnus, réparations, mots appris et oubliés, film par film '
                'et semaine par semaine. Rien n\'est envoyé.'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => AiStatsScreen(stats: widget.aiStats!, onSpeak: widget.onSpeak),
            )),
          ),
        ],
        if (widget.misread != null) ..._misreadSection(widget.misread!),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Ignorer le texte fixe'),
          subtitle: const Text(
              'Un texte qui ne change pas pendant plus de 20 secondes (logo de la chaîne, '
              'heure, titre d\'un menu) n\'est pas lu. Il est encadré en gris.'),
          value: s.ignoreStatic,
          onChanged: (v) => setState(() => s.ignoreStatic = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Seulement les sous-titres'),
          subtitle: const Text(
              'Les menus, les panneaux et enseignes de l\'image, les bandeaux, l\'heure et '
              'les adresses web ne sont pas lus. VoxLiso apprend la taille et la place des '
              'sous-titres sur les premiers qu\'il lit. Ce qui est écarté est encadré en gris.'),
          value: s.subtitlesOnly,
          onChanged: (v) => setState(() => s.subtitlesOnly = v),
        ),
        if (!Premium.instance.has(PlusFeature.blackScreen))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Écran noir pendant la lecture'),
            subtitle: const Text('Avec VoxLiso Plus : après 8 secondes sans toucher le '
                'téléphone, l\'écran passe au noir pour ne pas gêner et économiser la batterie.'),
            trailing: Icon(Icons.lock_outline, color: theme.colorScheme.primary),
            onTap: () => openPlusScreen(context, reason: PlusFeature.blackScreen),
          )
        else
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Écran noir pendant la lecture'),
            subtitle: const Text(
                'En option : pendant la lecture, après 8 secondes sans toucher l\'écran, il passe '
                'au noir pour ne pas gêner dans le noir et économiser la batterie. '
                'Touchez-le pour le rallumer.'),
            value: s.blackScreen,
            onChanged: (v) => setState(() => s.blackScreen = v),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Mode photo'),
          subtitle: const Text(
              'Analyse de vraies photos au lieu de la vidéo : plus lent (≈1 s), '
              'mais plus fiable sur certains téléphones. Sur iPhone, un bruit '
              "d'appareil photo peut se faire entendre."),
          value: s.photoMode,
          onChanged: (v) => setState(() => s.photoMode = v),
        ),
        if (Platform.isAndroid)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Voix seulement dans les écouteurs'),
            subtitle: const Text(
                'Sans écouteurs (Bluetooth ou à fil) connectés, la voix reste coupée, pour ne '
                'pas gêner les autres. S\'ils se déconnectent pendant le film, la voix '
                's\'arrête aussitôt au lieu de passer sur le haut-parleur.'),
            value: s.headphonesOnly,
            onChanged: (v) => setState(() => s.headphonesOnly = v),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Couper la phrase en cours'),
          subtitle: const Text(
              'Quand un nouveau sous-titre apparaît, on passe directement à lui.'),
          value: s.interrupt,
          onChanged: (v) => setState(() => s.interrupt = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Ignorer les descriptions sonores'),
          subtitle: const Text('Ne pas lire [Musique], (rires), ♪…'),
          value: s.removeSoundTags,
          onChanged: (v) => setState(() => s.removeSoundTags = v),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: () {
            widget.onResetZone();
            setState(() {});
          },
          icon: const Icon(Icons.crop_free),
          label: const Text('Remettre la zone des sous-titres par défaut'),
        ),
        const SizedBox(height: 8),
        Text('VoxLiso version $kAppVersion', style: theme.textTheme.bodySmall),
        Text('Application créée par $kAppAuthor', style: theme.textTheme.bodySmall),
        if (Updater.supported) ...[
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _checkingUpdate
                  ? null
                  : () async {
                      setState(() {
                        _checkingUpdate = true;
                        _updateResult = null;
                      });
                      final r = await widget.onCheckUpdate();
                      if (mounted) {
                        setState(() {
                          _checkingUpdate = false;
                          _updateResult = r.message;
                          _update = r.update;
                        });
                      }
                    },
              icon: _checkingUpdate
                  ? const SizedBox(
                      width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.system_update),
              label: const Text('Rechercher une mise à jour'),
            ),
          ),
          if (_updateResult != null)
            Text(_updateResult!, style: theme.textTheme.bodySmall)
          else if (_update != null)
            Text('Version ${_update!.version} disponible.', style: theme.textTheme.bodySmall),
          if (_update != null) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: () => widget.onUpdate(_update!),
                icon: const Icon(Icons.download),
                label: Text('Mettre à jour vers la ${_update!.version}'),
              ),
            ),
          ],
        ],
      ];
}
