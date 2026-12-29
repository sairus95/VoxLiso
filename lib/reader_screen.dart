import 'dart:async';
import 'dart:io' show Directory, File, Platform;
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:camera_android/camera_android.dart' show AndroidCamera;
// Module caméra CameraX, livré avec « camera » : pour la caméra haute définition.
// ignore: depend_on_referenced_packages
import 'package:camera_android_camerax/camera_android_camerax.dart' show AndroidCameraCameraX;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'ai_stats.dart';
import 'aim_beep.dart';
import 'camera_input.dart';
import 'enhance.dart';
import 'exposure_guide.dart';
import 'level.dart';
import 'history.dart';
import 'logo.dart';
import 'plus_screen.dart';
import 'premium.dart';
import 'language_detector.dart';
import 'languages.dart';
import 'roi_overlay.dart';
import 'punctuation.dart';
import 'reading_pipeline.dart';
import 'reading_vote.dart';
import 'screen_capture.dart';
import 'sentence_joiner.dart';
import 'settings.dart';
import 'settings_sheet.dart';
import 'zoom_steps.dart';
import 'speech_service.dart';
import 'speech_text.dart';
import 'spell_fixer.dart';
import 'static_filter.dart';
import 'subtitle_locator.dart';
import 'subtitle_style.dart';
import 'subtitle_tracker.dart';
import 'system_bridge.dart';
import 'text_tools.dart';
import 'translator.dart';
import 'zone_profiles.dart';
import 'updater.dart';
import 'tutorial.dart';
import 'version.dart';
import 'voices.dart';
import 'language_model.dart';
import 'misread.dart';
import 'phrase_book.dart';
import 'word_learner.dart';
import 'word_sync.dart';
import 'zones.dart';

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key, required this.settings});
  final AppSettings settings;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> with WidgetsBindingObserver {
  /// Moteur de reconnaissance, selon l'écriture des sous-titres (latin, chinois…).
  SubtitleScript _script = SubtitleScript.latin;
  TextRecognizer _recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  final SpeechService _speech = SpeechService();
  late final SubtitleTracker _tracker;
  late final LanguageDetector _langDetector;
  bool _locking = false;

  /// Orientation de l'interface (mise à jour à chaque affichage).
  bool _uiLandscape = false;

  CameraController? _controller;
  CameraDescription? _camera;
  bool _initializing = false;
  bool _closed = false;
  bool _busy = false;
  bool _reading = false;

  /// Lecture en pause (bouton « Pause » de la notification ou de l'écran).
  bool _paused = false;

  /// Écouteurs connectés (réglage « Voix seulement dans les écouteurs »).
  bool _headphones = true;
  int _photoLoopId = 0;
  DateTime _lastFrame = DateTime.fromMillisecondsSinceEpoch(0);

  List<DetectedBox> _boxes = const [];
  String _diag = 'En attente de la première image…';
  bool _textOutsideOnly = false;

  double _exposure = 0;
  double _minExposure = 0;
  double _maxExposure = 0;

  /// Luminosité réglée à la main (curseur, profil) : plus d'exposition
  /// automatique. Curseur remis à 0 : automatique de nouveau.
  bool _exposureManual = false;
  final ExposureGuide _exposureGuide = ExposureGuide();

  /// Point de mesure de la lumière et de mise au point envoyé à la caméra
  /// (centre de la zone jaune), et quand.
  Offset? _meterPoint;
  DateTime? _meterAt;
  String _lastSpoken = '';

  /// Texte d'origine quand [_lastSpoken] est une traduction.
  String _lastOriginal = '';
  String? _translateWarning;

  /// Moteur de la dernière traduction : « DeepL » ou « hors ligne ».
  String _translationEngine = '';

  final VoiceCatalog _catalog = VoiceCatalog();
  final SubtitleTranslator _translator = SubtitleTranslator();

  /// Les sous-titres sont traités l'un après l'autre (détection de langue,
  /// traduction) pour être dits dans l'ordre.
  Future<void> _speakChain = Future<void>.value();

  /// Sous-titres prêts à dire, dans l'ordre (29/12/2026, traduction en temps
  /// réel) : la traduction d'un sous-titre se fait pendant que les suivants
  /// sont préparés, mais ils sont dits dans l'ordre où ils sont apparus.
  Future<void> _sayChain = Future<void>.value();

  /// Change à chaque arrêt ou pause : une traduction qui arrive après n'est pas dite.
  int _sayGen = 0;

  final SubtitleHistory _history = SubtitleHistory();

  /// Texte fixe (logo, heure, menu) : ignoré après 20 s sans changement.
  final StaticTextFilter _staticFilter = StaticTextFilter();

  /// Aspect des sous-titres appris (taille, place) : écarte menus et panneaux.
  final SubtitleStyle _style = SubtitleStyle();

  String _styleKey = '';

  /// Écran noir pendant la lecture.
  bool _dimmed = false;
  Timer? _dimTimer;
  static const Duration _dimDelay = Duration(seconds: 8);

  /// Nouvelle version disponible sur GitHub.
  UpdateInfo? _update;

  /// Correction des mots mal lus (dictionnaires par langue).
  final SpellFixer _spell = SpellFixer();

  /// Mots appris sur les films lus (noms, erreurs de lecture, suites de mots).
  late final WordLearner _learner;

  /// « Mal lu » : dernière image analysée (mode caméra), dernier sous-titre dit,
  /// dernier signalé, et signalements gardés sur le téléphone.
  CameraImage? _frameImage;
  _SaidRecord? _lastSaid;
  _SaidRecord? _lastReported;
  MisreadLog? _misread;

  /// Évolution de l'IA : une session par lecture (rien n'est envoyé).
  late final AiStats _aiStats = AiStats.decode(s.aiStatsJson);

  Timer? _aiTimer;

  void _startAiSession({bool resume = false}) {
    final now = DateTime.now();
    if (resume) {
      _aiStats.resumeSession(now,
          learnedTotal: _learner.learnedTotal, forgottenTotal: _learner.forgottenTotal);
    } else {
      _aiStats.startSession(now,
          learnedTotal: _learner.learnedTotal, forgottenTotal: _learner.forgottenTotal);
    }
    // Film enregistré toutes les 30 s : rien n'est perdu si l'application se
    // ferme ou si le téléphone l'arrête (07/12/2026).
    _aiTimer?.cancel();
    _aiTimer = Timer.periodic(const Duration(seconds: 30), (_) => _saveAiStats());
  }

  /// État affiché dans « Évolution de l'IA » (10/12/2026, « l'historique de
  /// l'apprentissage ne fonctionne pas ») : de quoi voir ce qui coince.
  String _aiStatus() {
    final mode = s.screenSource ? 'mode écran' : 'mode caméra';
    final reading = !_reading
        ? 'Lecture arrêtée.'
        : _paused
            ? 'Lecture en pause ($mode).'
            : 'Lecture en cours ($mode).';
    final film = _reading
        ? (_aiStats.running ? ' Session en cours comptée.' : ' Attention : aucune session en cours, rien n\'est compté.')
        : '';
    final learn = s.learnWords
        ? 'Apprentissage activé : ${_learner.wordCount()} mot(s) appris en tout.'
        : 'Apprentissage désactivé (Réglages, « Apprendre les mots ») : aucun mot n\'est appris.';
    final last = _aiStats.sessions.isEmpty ? null : _aiStats.sessions.last;
    String two(int n) => n.toString().padLeft(2, '0');
    final saved = last == null
        ? ' Aucune session enregistrée.'
        : ' Dernière session enregistrée : ${two(last.start.day)}/${two(last.start.month)} à '
            '${last.start.hour} h ${two(last.start.minute)}, ${last.subtitles} sous-titres.';
    return 'VoxLiso $kAppVersion. $reading$film $learn '
        'Depuis l\'ouverture : ${_aiStats.spoken} sous-titre(s) dit(s), ${_aiStats.counted} compté(s) pour l\'IA.'
        '$saved';
  }

  /// Enregistre le film en cours sans le terminer.
  void _saveAiStats() {
    if (!_aiStats.running) return;
    _aiStats.checkpoint(DateTime.now(),
        learnedTotal: _learner.learnedTotal, forgottenTotal: _learner.forgottenTotal);
    s.aiStatsJson = _aiStats.encode();
  }

  void _endAiSession() {
    _aiTimer?.cancel();
    _aiTimer = null;
    if (!_aiStats.running) return;
    _aiStats.endSession(DateTime.now(),
        learnedTotal: _learner.learnedTotal, forgottenTotal: _learner.forgottenTotal);
    s.aiStatsJson = _aiStats.encode();
  }

  /// Bouts de phrase connus, par langue (refaits quand la base de départ arrive).
  final Map<String, PhraseBook> _phraseBooks = {};
  PhraseBook _phrasesFor(String lang) =>
      _phraseBooks[lang] ??= PhraseBook.build(lang, base: _learner.baseOf(lang));

  /// Liste commune des mots (dépôt GitHub) et partage des mots appris.
  late final WordSync _wordSync;
  Timer? _learnSaveTimer;

  /// Dernier mot appris (affiché au diagnostic).
  String _lastLearned = '';

  /// Phrase coupée en attente de sa suite (traduction) : texte, langue et
  /// position de la réplique (pour garder la voix du bon personnage).
  ({String text, String lang, int index})? _held;
  Timer? _heldTimer;
  static const Duration _holdDelay = Duration(milliseconds: 3500);

  /// Repérage automatique des sous-titres en cours (null = inactif).
  SubtitleLocator? _locator;
  Timer? _locTimer;
  int _locSeconds = 0;
  bool _locScreenLandscape = false;

  // Lecture de l'écran du téléphone (Android).
  final ScreenCapture _screen = ScreenCapture();
  List<DetectedBox> _screenBoxes = const [];
  bool _screenBoxesLandscape = false;

  /// Bande d'écran affichée et réglée : portrait ou paysage.
  bool _screenEditLandscape = false;
  String? _error;
  bool _voiceMissing = false;

  double _zoom = 1;
  double _minZoom = 1;
  double _maxZoom = 1;

  AppSettings get s => widget.settings;

  /// Langue de traduction choisie, si VoxLiso Plus permet de traduire.
  String get _translateTo =>
      Premium.instance.has(PlusFeature.translation) ? s.translateTo : '';

  void _onPremium() {
    if (!mounted || _closed) return;
    // Plus acheté : le moteur de voix choisi s'applique tout de suite.
    if (_voicesUnlocked && s.ttsEngine.isNotEmpty) _speech.setEngine(s.ttsEngine);
    setState(() {});
  }

  /// Choix des voix (voix, moteur, hauteur) : VoxLiso Plus.
  bool get _voicesUnlocked => Premium.instance.has(PlusFeature.voices);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemBridge.listen(onReadingAction: _onReadingAction, onHeadphones: _onHeadphones);
    SystemBridge.headphonesConnected().then((v) {
      _headphones = v;
      _applyMute();
    });
    _learner = WordLearner.fromJson(s.learnedWordsJson)..enabled = s.learnWords;
    // Chaque dictionnaire chargé reçoit les mots appris de sa langue.
    _spell.onLoaded = (lang, list) {
      _learner.bind(lang, list);
      // Base de départ du modèle de langue (suites de mots courantes), si la langue en a une.
      BaseLanguageModel.load(lang).then((base) {
        if (base != null) {
          _learner.setBase(lang, base);
          _phraseBooks.remove(lang);
        }
      });
    };
    _wordSync = WordSync(
        store: s, learner: _learner, appVersion: kAppVersion, onLearnedChanged: _saveLearned);
    // Premier lancement (après le tutoriel) ou première ouverture après la mise
    // à jour : on demande une fois l'accord pour partager les mots appris.
    Future.delayed(const Duration(milliseconds: 1500), _askShareWords);
    _openMisreadLog();
    // Une fois par jour au plus, un peu après l'ouverture (pas pendant le démarrage de la caméra).
    Future.delayed(const Duration(seconds: 20), () {
      if (!_closed) _wordSync.run();
    });
    _tracker = SubtitleTracker(stableFrames: s.stableFrames)
      ..fastClean = s.reactivity < 2
      // Dictionnaire de la langue lue : départage les lectures (« raisori » / « raison »).
      ..dictionary = () {
        final lang = s.autoLang ? _langDetector.current : s.lang;
        final list = _spell.loaded(lang);
        if (list == null) _spell.load(lang);
        return list;
      }
      // Suites de mots apprises : départagent deux lectures qui sont de vrais mots.
      ..context = () => _learner.contextFor(s.autoLang ? _langDetector.current : s.lang);
    // Mode Auto : les autres langues en alphabet latin (néerlandais, polonais…)
    // sont aussi reconnues, pour être traduites.
    _langDetector = LanguageDetector(
      s.detectedLang,
      accept: (code) =>
          kOtherLanguages.containsKey(code) && SubtitleTranslator.canTranslate(code),
    );
    _translator
      ..deeplKey = s.effectiveDeeplKey
      ..azureKey = s.effectiveAzureKey
      ..azureRegion = s.effectiveAzureRegion;
    _history.decode(s.historyJson);
    Premium.instance.addListener(_onPremium);
    // Lecture de l'écran réservée à VoxLiso Plus.
    if (s.screenSource && !Premium.instance.has(PlusFeature.screen)) s.source = 'camera';
    // Barre de langue : « Auto » ou la langue du téléphone. Une autre langue
    // choisie avant (barre de 6 langues, jusqu'à la v1.0.68) revient à « Auto ».
    if (!s.autoLang && s.lang != _phoneLang.code) s.lang = 'auto';
    // La traduction revient (29/12/2026, temps réel) : une seule fois, les
    // sous-titres dans une autre langue sont lus dans celle du téléphone, si
    // rien n'avait été choisi (Réglages > Traduction > « Lire les sous-titres en »).
    if (kTranslationEnabled && !s.translationSetUp) {
      if (s.translateTo.isEmpty) s.translateTo = _phoneLang.code;
      s.translationSetUp = true;
    }
    _applyScript();
    if (ScreenCapture.isAvailable) {
      _screen.listen();
      _screen.frames.listen(_onScreenFrame);
      _screen.stopped.listen((_) => _stopReading());
      _screen.isRunning().then((running) {
        // Capture restée active (application rouverte) : on reprend la lecture,
        // et le film en cours dans « Évolution de l'IA » (07/12/2026 : il
        // n'était plus compté, « impossible d'évaluer »).
        if (running && s.screenSource && mounted) {
          setState(() => _reading = true);
          _startAiSession(resume: true);
        }
      });
    } else if (s.screenSource) {
      s.source = 'camera';
    }
    _speech.interrupt = s.interrupt;
    _speech.autoRate = s.autoRate;
    _speech.boost.addListener(_onBoost);
    _zoom = s.zoom;
    _start();
  }

  Future<void> _start() async {
    await _speech.init();
    if (_voicesUnlocked && s.ttsEngine.isNotEmpty) await _speech.setEngine(s.ttsEngine);
    _catalog.load(await _speech.rawVoices());
    // Traduction désactivée : le traducteur du téléphone n'est pas démarré.
    if (kTranslationEnabled) _translator.refresh();
    _autoCheckUpdate();
    await _applyVoice();
    await _initCamera();
    _startLevel();
  }

  /// Vitesse automatique : la voix accélère, on l'affiche (« voix ×1,2 »).
  void _onBoost() {
    if (mounted && !_closed) setState(() {});
  }

  /// Voix utilisée : la langue choisie, ou la dernière langue détectée en mode Auto.
  SubtitleLanguage get _voice => languageFor(s.autoLang ? _langDetector.current : s.lang);

  Future<void> _applyVoice() async {
    final ok = await _speech.configure(
      locale: _voice.ttsLocale,
      rate: s.rate,
    );
    if (mounted) setState(() => _voiceMissing = !ok);
  }

  // ---------------------------------------------------------------- caméra

  Future<void> _initCamera() async {
    if (_initializing || _controller != null || _closed || s.screenSource) return;
    _initializing = true;
    try {
      // Android : le module caméra habituel limite le flux d'images à
      // 1280 × 720 ; « Caméra haute définition » (essai) prend CameraX, qui
      // donne du 1920 × 1080 (retour du 11/12/2026 : « beaucoup de mots sont
      // mal lus ou loupés », petits sous-titres de jeu vidéo).
      if (Platform.isAndroid) {
        if (s.hdCamera) {
          AndroidCameraCameraX.registerWith();
        } else {
          AndroidCamera.registerWith();
        }
        _hdCameraOn = s.hdCamera;
      }
      final cams = await availableCameras();
      if (cams.isEmpty) {
        _setError('Aucune caméra trouvée sur cet appareil.');
        return;
      }
      _camera = cams.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cams.first,
      );
      final c = CameraController(
        _camera!,
        ResolutionPreset.veryHigh, // 1080p : petits sous-titres plus lisibles
        enableAudio: false,
        imageFormatGroup:
            Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
      );
      await c.initialize();
      if (_closed || !mounted) {
        await c.dispose();
        return;
      }
      try {
        await c.setFocusMode(FocusMode.auto);
      } catch (_) {}
      try {
        _minZoom = await c.getMinZoomLevel();
        _maxZoom = math.min(await c.getMaxZoomLevel(), 8.0);
        final double zoomMax = math.max(_minZoom, _maxZoom);
        _zoom = _zoom.clamp(_minZoom, zoomMax).toDouble();
        await c.setZoomLevel(_zoom);
      } catch (_) {
        _minZoom = 1.0;
        _maxZoom = 1.0;
        _zoom = 1.0;
      }
      try {
        _minExposure = await c.getMinExposureOffset();
        _maxExposure = await c.getMaxExposureOffset();
        _exposure = 0;
        _exposureManual = false;
        _exposureGuide.reset();
      } catch (_) {
        _minExposure = 0;
        _maxExposure = 0;
      }
      _meterPoint = null;
      if (!s.photoMode) await c.startImageStream(_onFrame);
      if (_closed || !mounted) {
        await c.dispose();
        return;
      }
      setState(() {
        _controller = c;
        _error = null;
      });
      c.addListener(_syncOrientation);
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncOrientation());
      if (s.photoMode) _startPhotoLoop();
    } on CameraException catch (e) {
      _setError(e.code.contains('Access') || e.code.contains('ermission')
          ? "L'accès à la caméra a été refusé.\n"
              "Autorisez-le dans Réglages > Applications > VoxLiso > Autorisations, puis réessayez."
          : 'Erreur caméra : ${e.description ?? e.code}');
    } catch (e) {
      _setError('Erreur au démarrage de la caméra : $e');
    } finally {
      _initializing = false;
    }
  }

  void _setError(String message) {
    if (mounted) setState(() => _error = message);
  }

  Future<void> _releaseCamera() async {
    _stopPhotoLoop();
    final c = _controller;
    _controller = null;
    c?.removeListener(_syncOrientation);
    if (mounted && !_closed) setState(() => _boxes = const []);
    if (c != null) {
      try {
        if (c.value.isStreamingImages) await c.stopImageStream();
      } catch (_) {}
      await c.dispose();
    }
  }

  // ---------------------------------------------------------- orientation
  //
  // L'image de la caméra est orientée comme l'interface : portrait, ou
  // paysage du bon côté. Si la rotation automatique du téléphone est
  // désactivée, l'interface reste en portrait et l'image aussi.

  /// Orientation utilisée pour l'analyse et l'aperçu. Elle suit l'interface :
  /// portrait = portrait (comme en 1.0.14, quoi que dise le module caméra) ;
  /// paysage = le côté indiqué par le capteur.
  DeviceOrientation get _orientation {
    if (!_uiLandscape) return DeviceOrientation.portraitUp;
    final c = _controller;
    if (c != null) {
      final d = c.value.deviceOrientation;
      if (isLandscape(d)) return d;
      final l = c.value.lockedCaptureOrientation;
      if (l != null && isLandscape(l)) return l;
    }
    return DeviceOrientation.landscapeLeft;
  }

  bool get _landscape => isLandscape(_orientation);

  /// Partie de l'image caméra visible dans l'aperçu 16:9 (fractions 0..1,
  /// image « à l'endroit »). Identité si la caméra filme déjà en 16:9.
  ({double ox, double oy, double vw, double vh}) get _crop {
    const full = (ox: 0.0, oy: 0.0, vw: 1.0, vh: 1.0);
    final c = _controller;
    if (c == null || !c.value.isInitialized) return full;
    final ar = c.value.aspectRatio; // largeur / hauteur, capteur en paysage
    final image = _landscape ? ar : 1 / ar;
    final display = _wide ? 16 / 9 : 9 / 16;
    if ((image - display).abs() < 0.01) return full;
    if (image > display) {
      final vw = display / image;
      return (ox: (1 - vw) / 2, oy: 0.0, vw: vw, vh: 1.0);
    }
    final vh = image / display;
    return (ox: 0.0, oy: (1 - vh) / 2, vw: 1.0, vh: vh);
  }

  /// Vue 16:9 : en paysage, et en portrait si le réglage est activé (par défaut).
  bool get _wide => _landscape || s.frame169;

  // La bande est réglée sur la vue affichée : une seule bande pour toutes les
  // vues 16:9 (portrait comme paysage), une autre pour la vue 9:16.
  double get _roiTop => _wide ? s.roiTopLandscape : s.roiTop;
  double get _roiBottom => _wide ? s.roiBottomLandscape : s.roiBottom;

  void _setRoi(double top, double bottom) {
    if (_wide) {
      s.roiTopLandscape = top;
      s.roiBottomLandscape = bottom;
    } else {
      s.roiTop = top;
      s.roiBottom = bottom;
    }
  }

  void _syncOrientation() {
    final c = _controller;
    if (c == null || !c.value.isInitialized || !mounted || _closed || _locking) return;
    _uiLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final locked = c.value.lockedCaptureOrientation;
    final want = _orientation;
    if (locked == want) return;
    _locking = true;
    c.lockCaptureOrientation(want).catchError((_) {}).whenComplete(() {
      _locking = false;
      if (mounted && !_closed) setState(() {});
    });
  }

  @override
  void didChangeMetrics() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncOrientation());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _undim();
    // Application cachée : apprentissage et film enregistrés tout de suite.
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      if (_learnSaveTimer != null) _saveLearned();
      _saveAiStats();
    }
    // Mode écran : la lecture continue pendant que l'on regarde la vidéo.
    if (s.screenSource) return;
    // Pas sur « inactive » : le volet des notifications (bouton Pause) ou une
    // fenêtre du système rendent l'application inactive sans la cacher.
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      if (_controller != null) {
        _stopReading();
        _releaseCamera();
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_controller == null && _error == null) _initCamera();
    }
  }

  // ------------------------------------------------------- analyse d'image

  void _onFrame(CameraImage image) {
    if (_busy || _closed || (_reading && _paused)) return;
    final now = DateTime.now();
    if (now.difference(_lastFrame) < s.frameInterval) return;
    _lastFrame = now;
    _busy = true;
    _processFrame(image).whenComplete(() => _busy = false);
  }

  Future<void> _processFrame(CameraImage image) async {
    final cam = _camera;
    if (cam == null) return;
    _frameImage = image; // pour l'image jointe à un « Mal lu »
    _adjustCamera(image, cam);
    final info = describeCameraImage(image);
    final frame = buildInputImage(image, cam, _orientation);
    if (frame == null) {
      _setDiag('⚠ Format d\'image non pris en charge : $info');
      return;
    }

    final RecognizedText result;
    final started = DateTime.now();
    try {
      result = await _recognizer.processImage(frame.image);
    } catch (e) {
      _setDiag('⚠ Erreur de reconnaissance : $e\n$info');
      return;
    }
    if (_closed || !mounted) return;
    final ms = DateTime.now().difference(started).inMilliseconds;
    // Image renforcée, pendant la lecture : chaque image est relue une 2e fois sur
    // la zone agrandie et contrastée, et les deux lectures sont comparées mot à mot.
    final enhance = s.enhance && _reading && Premium.instance.has(PlusFeature.enhance);
    final found = _handleResult(result, frame.uprightSize, info, ms, feedTracker: !enhance);
    if (!_reading) _aimBeep(found);
    if (!enhance) return;
    // Lecture normale déjà nette (mots connus, ML Kit sûr) : dite tout de suite,
    // sans 2e lecture (≈ 0,3 s de gagnées, et l'image suivante arrive plus tôt).
    if (!found.fromMirror && found.inZone.isNotEmpty && _cleanLines(found.inZone)) {
      _onLines(found.inZone.map((l) => l.text).toList(),
          confidence: _confidenceOf(found.inZone), geoms: found.geoms);
      return;
    }
    final main = found.fromMirror ? const <TextLine>[] : found.inZone;
    final up = frame.uprightSize;
    final second = await _enhancedPass(image, cam,
        showBoxes: main.isEmpty, visibleLines: _lastRealVisible, seen: [
      for (final l in main)
        Rect.fromLTRB(l.boundingBox.left / up.width, l.boundingBox.top / up.height,
            l.boundingBox.right / up.width, l.boundingBox.bottom / up.height),
    ]);
    if (_closed || !mounted) return;
    if (main.isNotEmpty) {
      _onLines(
        found.inZone.map((l) => l.text).toList(),
        confidence: _confidenceOf(found.inZone),
        alternative: second == null || second.isEmpty
            ? null
            : OcrReading(_keyed(second.map((l) => l.text).toList()),
                confidence: _confidenceOf(second)),
        geoms: found.geoms,
      );
    } else if (second != null && second.isNotEmpty) {
      // Rien dans la zone sur l'image normale : la lecture renforcée seule.
      _onLines(second.map((l) => l.text).toList(), confidence: _confidenceOf(second));
    } else {
      // Toujours rien dans la zone : la zone du haut (ou rien).
      _onLines(found.inZone.map((l) => l.text).toList(),
          confidence: _confidenceOf(found.inZone), geoms: found.geoms);
    }
  }

  /// Confiance de ML Kit pour chaque mot (Android ; rien sur iPhone).
  /// Bip de cadrage avant la lecture (réglage « Bips pour cadrer la télé ») :
  /// texte dans la zone jaune -> bip, d'autant plus aigu qu'il est lisible.
  void _aimBeep(({List<TextLine> all, List<TextLine> inZone, bool fromMirror, List<SeenGeom> geoms}) found) {
    if (!s.aimBeeps || s.screenSource || found.fromMirror || _speech.muted) return;
    final hz = aimBeepHz(
      found.inZone.length,
      readabilityFromConfidence([
        for (final l in found.inZone)
          for (final e in l.elements)
            if (e.confidence != null) e.confidence!,
      ]),
    );
    if (hz != null) SystemBridge.beep(hz);
  }

  static Map<String, double> _confidenceOf(Iterable<TextLine> lines) {
    final out = <String, double>{};
    for (final line in lines) {
      for (final e in line.elements) {
        final c = e.confidence;
        if (c == null) continue;
        final key = normalizeForCompare(e.text);
        if (key.isEmpty) continue;
        final prev = out[key];
        if (prev == null || c > prev) out[key] = c;
        // Chinois, japonais : le vote compare caractère par caractère.
        if (hasCjk(e.text)) {
          for (final r in e.text.runes) {
            if (!isCjkRune(r)) continue;
            final ch = String.fromCharCode(r);
            final p = out[ch];
            if (p == null || c > p) out[ch] = c;
          }
        }
      }
    }
    return out;
  }

  /// 2e lecture de la zone seule, recadrée, contrastée et agrandie : pour les
  /// sous-titres pâles, à contour, lointains ou avec des reflets.
  /// Renvoie les lignes lues dans la zone (null si l'image n'a pas pu être lue).
  /// [showBoxes] : afficher ses cadres (quand l'image normale n'a rien trouvé).
  /// [seen] : lignes retenues sur l'image normale (fractions de l'image) ; le
  /// recadrage les contient en entier, même si elles dépassent de la zone.
  Future<List<TextLine>?> _enhancedPass(CameraImage image, CameraDescription cam,
      {required bool showBoxes, int visibleLines = 0, List<Rect> seen = const []}) async {
    final crop = _crop;
    final zone = Rect.fromLTRB(
      crop.ox + s.roiLeft * crop.vw,
      crop.oy + _roiTop * crop.vh,
      crop.ox + s.roiRight * crop.vw,
      crop.oy + _roiBottom * crop.vh,
    );
    final visible = Rect.fromLTRB(crop.ox, crop.oy, crop.ox + crop.vw, crop.oy + crop.vh);
    final e = buildEnhancedInput(image, cam, _orientation, enhancedCrop(zone, seen, visible));
    if (e == null) return null;
    final RecognizedText result;
    final started = DateTime.now();
    try {
      result = await _recognizer.processImage(e.image);
    } catch (_) {
      return null;
    }
    if (_closed || !mounted) return null;
    final ms = DateTime.now().difference(started).inMilliseconds;
    final read = <(TextLine, Rect)>[];
    for (final block in result.blocks) {
      for (final line in block.lines) {
        final full = e.toFull(line.boundingBox);
        // Coupée par le bord du recadrage : lettres ou mots en moins, écartée.
        if (!touchesCropEdge(full, e.zone)) read.add((line, full));
      }
    }
    // Même règle que l'image normale (zone, et ligne voisine d'un sous-titre).
    final found = [
      for (final i in linesInZone([for (final r in read) r.$2], zone)) read[i],
    ];
    found.sort((a, b) {
      final dy = a.$2.center.dy - b.$2.center.dy;
      if (dy.abs() < math.min(a.$2.height, b.$2.height) * 0.5) {
        return a.$2.left.compareTo(b.$2.left);
      }
      return dy < 0 ? -1 : 1;
    });
    final fixedIdx = s.ignoreStatic
        ? _staticFilter.update([for (final f in found) f.$1.text])
        : const <int>{};
    final unfixed = [
      for (var i = 0; i < found.length; i++)
        if (!fixedIdx.contains(i)) found[i],
    ];
    final style = _onlySubtitles(unfixed, (f) => SeenGeom(f.$2, f.$1.text, angle: f.$1.angle),
        zone: zone, visible: visibleLines, key: _cameraStyleKey);
    final kept = style.kept;
    Rect toDisplay(Rect r) => Rect.fromLTRB(
          (r.left - crop.ox) / crop.vw,
          (r.top - crop.oy) / crop.vh,
          (r.right - crop.ox) / crop.vw,
          (r.bottom - crop.oy) / crop.vh,
        );
    setState(() {
      if (showBoxes) {
        _boxes = [
          ..._boxes,
          for (var i = 0; i < found.length; i++)
            DetectedBox(toDisplay(found[i].$2), kept.contains(found[i]),
                fixed: !kept.contains(found[i])),
        ];
      }
      _diag = '$_diag\nImage renforcée : ${kept.length} ligne(s) lue(s) · ${ms}ms';
    });
    return [for (final k in kept) k.$1];
  }

  /// Exploite le résultat de l'OCR (flux vidéo ou photo) : cadres, diagnostic, lecture.
  /// Renvoie les lignes trouvées et celles retenues dans la zone.
  /// Sous-titres en haut de l'image : réglage activé et VoxLiso Plus.
  bool get _topSubtitlesOn => s.topSubtitles && Premium.instance.has(PlusFeature.topSubtitles);

  /// Zone miroir de la caméra (sous-titres en haut), si activée.
  (double, double)? get _cameraMirror => _topSubtitlesOn ? mirrorBand(_roiTop, _roiBottom) : null;

  /// Zone miroir de l'écran du téléphone : seulement en plein écran (en
  /// portrait, sous la vidéo, ce sont les commentaires).
  (double, double)? _screenMirror(bool landscape) {
    if (!_topSubtitlesOn || !landscape) return null;
    final (top, bottom) = _screenBand(true);
    return mirrorBand(top, bottom);
  }

  /// Tri de lecture : de haut en bas, puis de gauche à droite sur une même ligne.
  static int _byPosition(Rect ra, Rect rb) {
    final dy = ra.center.dy - rb.center.dy;
    if (dy.abs() < math.min(ra.height, rb.height) * 0.5) {
      return ra.left.compareTo(rb.left);
    }
    return dy < 0 ? -1 : 1;
  }

  ({List<TextLine> all, List<TextLine> inZone, bool fromMirror, List<SeenGeom> geoms})
      _handleResult(
    RecognizedText result,
    Size upright,
    String info,
    int ms, {
    bool feedTracker = true,
  }) {
    _lastFixedTexts = const [];
    final w = upright.width;
    final h = upright.height;
    final crop = _crop;
    // Bande jaune (fractions de l'aperçu 16:9) -> pixels de l'image analysée.
    final top = (crop.oy + _roiTop * crop.vh) * h;
    final bottom = (crop.oy + _roiBottom * crop.vh) * h;
    // Zone centrée : le texte des côtés (logos, heure, décor) est ignoré.
    final left = (crop.ox + s.roiLeft * crop.vw) * w;
    final right = (crop.ox + s.roiRight * crop.vw) * w;
    // Partie de l'image visible dans l'aperçu.
    final visible = Rect.fromLTRB(
        crop.ox * w, crop.oy * h, (crop.ox + crop.vw) * w, (crop.oy + crop.vh) * h);
    // Zone miroir (sous-titres en haut), lue seulement si la zone est vide.
    final mirror = _cameraMirror;
    final mTop = mirror == null ? 0.0 : (crop.oy + mirror.$1 * crop.vh) * h;
    final mBottom = mirror == null ? 0.0 : (crop.oy + mirror.$2 * crop.vh) * h;

    final all = <TextLine>[];
    for (final block in result.blocks) {
      for (final line in block.lines) {
        // Hors de l'aperçu : ni affichée ni lue.
        if (visible.contains(line.boundingBox.center)) all.add(line);
      }
    }
    // Lue si son centre est entre les bords gauche et droit de la zone et si
    // au moins la moitié de sa hauteur est entre les bords haut et bas ; plus
    // l'autre ligne d'un sous-titre sur deux lignes qui dépasse de la zone.
    final rects = [for (final l in all) l.boundingBox];
    final inIdx = linesInZone(rects, Rect.fromLTRB(left, top, right, bottom)).toSet();
    final lines = [
      for (var i = 0; i < all.length; i++)
        if (inIdx.contains(i)) all[i],
    ];
    final mirrorLines = <TextLine>[
      if (mirror != null)
        for (final i in linesInZone(rects, Rect.fromLTRB(left, mTop, right, mBottom)))
          if (!inIdx.contains(i)) all[i],
    ];
    lines.sort((a, b) => _byPosition(a.boundingBox, b.boundingBox));
    mirrorLines.sort((a, b) => _byPosition(a.boundingBox, b.boundingBox));

    // Pixels de l'image -> fractions de l'aperçu 16:9 (pour les cadres).
    Rect frac(Rect r) => Rect.fromLTRB(
          (r.left / w - crop.ox) / crop.vw,
          (r.top / h - crop.oy) / crop.vh,
          (r.right / w - crop.ox) / crop.vw,
          (r.bottom / h - crop.oy) / crop.vh,
        );
    // Texte fixe (logo, heure, menu, titre en haut de l'image) : ignoré.
    final candidates = [...lines, ...mirrorLines];
    final fixedIdx = s.ignoreStatic
        ? _staticFilter.update([for (final l in candidates) l.text])
        : const <int>{};
    final fixed = {for (final i in fixedIdx) candidates[i]};
    _lastFixedTexts = [for (final l in fixed) l.text];
    if (fixed.isNotEmpty) {
      lines.removeWhere(fixed.contains);
      mirrorLines.removeWhere(fixed.contains);
    }
    // Seulement les sous-titres : menus, panneaux du décor, bandeaux écartés.
    SeenGeom geom(TextLine l) => _geomOf(l, w, h);
    final realVisible = _realCount(all.map((l) => l.text), [
      for (final l in all) (l.boundingBox.center.dx / w - crop.ox) / crop.vw,
    ]);
    _lastRealVisible = realVisible;
    final main = _onlySubtitles(lines, geom,
        zone: Rect.fromLTRB(left / w, top / h, right / w, bottom / h),
        visible: realVisible, key: _cameraStyleKey);
    final ignored = {...main.ignored};
    final reasons = {...main.reasons};
    lines
      ..clear()
      ..addAll(main.kept);
    if (lines.isEmpty && mirrorLines.isNotEmpty) {
      // Zone du haut : le décor y a souvent du texte, texte net exigé au début.
      final m = _onlySubtitles(mirrorLines, geom,
          zone: Rect.fromLTRB(left / w, mTop / h, right / w, mBottom / h),
          visible: realVisible, key: _cameraStyleKey, needClean: true);
      ignored.addAll(m.ignored);
      reasons.addAll(m.reasons);
      mirrorLines
        ..clear()
        ..addAll(m.kept);
    }
    // Rien dans la zone : les sous-titres sont peut-être en haut de l'image.
    final fromMirror = lines.isEmpty && mirrorLines.isNotEmpty;
    if (fromMirror) lines.addAll(mirrorLines);
    final boxes = [
      for (final l in all)
        DetectedBox(frac(l.boundingBox), lines.contains(l),
            fixed: fixed.contains(l) || ignored.contains(l)),
    ];
    final rawText = lines.map((l) => l.text).join(' / ');
    // Sous-titres trop petits dans l'image (moins de 18 pixels de haut) :
    // ML Kit lit mal les lettres ; mieux vaut zoomer ou rapprocher le téléphone.
    if (lines.isNotEmpty) {
      final hs = [for (final l in lines) l.boundingBox.height]..sort();
      _lineHeights.add(hs[hs.length ~/ 2]);
      if (_lineHeights.length > 8) _lineHeights.removeAt(0);
    }
    final smallPx = _smallSubtitles;
    if (smallPx != null && _reading && !_smallTold) {
      _smallTold = true;
      _speech.say('Les sous-titres sont petits : zoomez ou rapprochez le téléphone de l\'écran.',
          locale: 'fr-FR', voice: _primaryVoice('fr'));
    }
    setState(() {
      _boxes = boxes;
      _textOutsideOnly = lines.isEmpty && all.isNotEmpty && ignored.isEmpty;
      _diag = 'v$kAppVersion · ${_landscape ? 'paysage' : 'portrait'} · '
          '${s.photoMode ? 'Mode photo · ' : ''}$info · ${w.toInt()}×${h.toInt()} · ${ms}ms\n'
          'Texte trouvé : ${all.length} ligne(s), ${lines.length} '
          '${fromMirror ? 'dans la zone du haut' : 'dans la zone'}'
          '${fixed.isEmpty ? '' : ', ${fixed.length} fixe(s) ignorée(s)'}'
          '${ignored.isEmpty ? '' : ', ${ignored.length} ignorée(s) : ${reasons.join(', ')}'}'
          '${_style.learned ? '\nAspect des sous-titres appris' : ''}'
          '${smallPx == null ? '' : '\nSous-titres petits (${smallPx.round()} px de haut) : zoomez ou rapprochez le téléphone'}'
          '${_learnedDiag()}'
          '${!_exposureManual && _exposure != 0 ? '\nLuminosité automatique : ${_exposure.toStringAsFixed(1).replaceAll('.', ',')}' : ''}'
          '${_speech.pace.filmCps == null || _speech.pace.voiceCps == null ? '' : '\nRythme : sous-titres ${_speech.pace.filmCps!.round()} car./s, voix ${_speech.pace.voiceCps!.round()} car./s → ×${_speech.pace.factor.toStringAsFixed(2).replaceAll('.', ',')}'}'
          '${_speech.lastDelay == null ? '' : '\nVoix : ${_secs(_speech.lastDelay!)} après l\'apparition du sous-titre (moyenne ${_secs(_speech.averageDelay!)})'}'
          '${_speech.dropped == 0 ? '' : '\n${_speech.dropped} sous-titre(s) non dit(s) : voix trop en retard'}'
          '${_tracker.missed == 0 ? '' : '\n${_tracker.missed} sous-titre(s) vu(s) trop peu de temps, non dit(s)'}'
          '${rawText.isEmpty ? '' : '\n« $rawText »'}';
    });

    // Repérage automatique : toutes les lignes visibles, avec leur position.
    _locator?.add([for (final l in all) SeenLine(l.text, frac(l.boundingBox))]);

    final geoms = [for (final l in lines) geom(l)];
    if (_reading && feedTracker) {
      _onLines(lines.map((l) => l.text).toList(), confidence: _confidenceOf(lines), geoms: geoms);
    }
    return (all: all, inZone: lines, fromMirror: fromMirror, geoms: geoms);
  }

  /// Hauteur médiane des lignes de la zone (pixels) si elle reste sous
  /// 18 pixels sur au moins 5 images, sinon null.
  double? get _smallSubtitles {
    if (_lineHeights.length < 5) return null;
    final s = [..._lineHeights]..sort();
    final m = s[s.length ~/ 2];
    return m < 18 ? m : null;
  }

  static SeenGeom _geomOf(TextLine l, double w, double h) => SeenGeom(
        Rect.fromLTRB(l.boundingBox.left / w, l.boundingBox.top / h, l.boundingBox.right / w,
            l.boundingBox.bottom / h),
        l.text,
        angle: l.angle,
      );

  /// Zoom ou orientation changés : l'aspect des sous-titres est à réapprendre.
  String get _cameraStyleKey => 'cam|$_landscape|$_wide|${_zoom.toStringAsFixed(1)}';

  /// Réglage « Seulement les sous-titres » ([SubtitleStyle]) : lignes gardées,
  /// lignes écartées (menu, panneau, bandeau…), image pleine de texte.
  ({List<T> kept, Set<T> ignored, bool busy, Set<String> reasons}) _onlySubtitles<T>(
    List<T> lines,
    SeenGeom Function(T) geom, {
    required Rect zone,
    required int visible,
    required String key,
    bool needClean = false,
  }) {
    if (!s.subtitlesOnly || lines.isEmpty) {
      return (kept: [...lines], ignored: <T>{}, busy: false, reasons: const <String>{});
    }
    if (key != _styleKey) {
      _styleKey = key;
      _style.reset();
    }
    final v = _style.filter([for (final l in lines) geom(l)],
        zone: zone, visibleLines: visible, dict: _tracker.dictionary?.call(), needClean: needClean);
    return (
      kept: [
        for (var i = 0; i < lines.length; i++)
          if (v.kept.contains(i)) lines[i],
      ],
      ignored: {for (final i in v.ignored) lines[i]},
      busy: v.busy,
      reasons: v.reasons,
    );
  }

  /// Lignes réelles d'une image ([isRealLine]) : pour reconnaître un menu ou une page.
  /// Seules comptent les lignes du milieu de l'image (de 20 à 80 % de la
  /// largeur) : un menu ou une page remplit le milieu, alors que l'interface
  /// d'un jeu vidéo (carte, munitions, notifications) est dans les coins
  /// (retour du 06/12/2026, GTA 6). [centers] : centre de chaque ligne en
  /// fraction de la largeur visible.
  int _realCount(Iterable<String> texts, [Iterable<double>? centers]) {
    final dict = _tracker.dictionary?.call();
    final t = texts.toList();
    final c = centers?.toList();
    var n = 0;
    for (var i = 0; i < t.length; i++) {
      if (c != null && i < c.length && (c[i] < 0.2 || c[i] > 0.8)) continue;
      if (isRealLine(t[i], dict)) n++;
    }
    return n;
  }

  /// Lignes réelles du milieu de la dernière image caméra ([_realCount]).
  int _lastRealVisible = 0;

  /// Lignes de la zone écartées comme texte fixe sur la dernière image.
  List<String> _lastFixedTexts = const [];

  /// Module caméra utilisé à l'ouverture (CameraX = haute définition).
  bool _hdCameraOn = false;

  /// Niveau à bulle : roulis du téléphone en degrés (null : à plat).
  final ValueNotifier<double?> _roll = ValueNotifier<double?>(null);
  final LevelFilter _levelFilter = LevelFilter();
  StreamSubscription<AccelerometerEvent>? _accelSub;
  int? _levelBandNow;
  DateTime _levelBandSince = DateTime.now();
  int? _levelSpokenBand;
  DateTime? _levelSpokenAt;

  /// Hauteur des lignes de la zone en pixels de l'image analysée (dernières
  /// images), pour prévenir quand les sous-titres sont trop petits.
  final List<double> _lineHeights = [];
  bool _smallTold = false;

  static String _secs(Duration d) =>
      '${(d.inMilliseconds / 1000).toStringAsFixed(1).replaceAll('.', ',')} s';

  /// Lignes lues -> texte suivi d'une image à l'autre : répliques séparées par
  /// [kPartSep], précédé de [kPartSep] si le sous-titre commence par un tiret.
  String _keyed(List<String> lineTexts) {
    final parts = subtitleParts(lineTexts, removeSoundTags: s.removeSoundTags);
    final firstLine =
        lineTexts.map((l) => l.trim()).firstWhere((l) => l.isNotEmpty, orElse: () => '');
    return joinParts(parts, dialogueStart: startsWithDash(firstLine));
  }

  /// Lignes retenues dans la bande (caméra ou écran) -> sous-titre à dire.
  /// [confidence] : confiance de ML Kit par mot ; [alternative] : 2e lecture
  /// de la même image (image renforcée), comparée mot à mot à la première.
  void _onLines(List<String> lineTexts,
      {Map<String, double> confidence = const {},
      OcrReading? alternative,
      List<SeenGeom> geoms = const []}) {
    // Zone vide parce que le sous-titre déjà dit est devenu « texte fixe »
    // (image figée, jeu en pause) : il est toujours là, ce n'est pas un blanc ;
    // sinon il serait oublié puis redit quand le filtre le laisse repasser.
    if (lineTexts.isEmpty &&
        _lastFixedTexts.isNotEmpty &&
        _tracker.isLastSaid(_keyed(_lastFixedTexts))) {
      return;
    }
    final toSay = _tracker.push(
      _keyed(lineTexts),
      confidence: confidence,
      alternatives: [if (alternative != null) alternative],
    );
    _takeFinished();
    if (toSay == null) return;
    // Un sous-titre est dit : sa taille et sa place servent à reconnaître les suivants.
    if (geoms.isNotEmpty) _style.learn(geoms, dict: _tracker.dictionary?.call());
    _sayTracked(toSay);
    // Deux sous-titres qui s'enchaînent : le nouveau, déjà net, suit aussitôt.
    final next = _tracker.takeReady();
    if (next != null) _sayTracked(next);
  }

  /// Lignes de la zone assez nettes pour être dites sans 2e lecture.
  ///
  /// Depuis le 10/12/2026 (« beaucoup de mots sont mal lus et l'application
  /// écourte », jeu vidéo) : il faut aussi que ML Kit soit très sûr de chaque
  /// mot (0,85 au moins) ; sinon la lecture renforcée relit la zone agrandie
  /// (≈ 0,3 s) et les deux lectures votent avant de parler. Sans confiance
  /// (iPhone), la 2e lecture est toujours faite.
  bool _cleanLines(List<TextLine> lines) {
    final conf = [
      for (final l in lines)
        for (final e in l.elements)
          if (e.confidence != null) e.confidence!,
    ];
    if (conf.isEmpty || conf.any((c) => c < 0.85)) return false;
    return ReadingVote.looksClean(
      _keyed(lines.map((l) => l.text).toList()),
      _tracker.dictionary?.call(),
      confidences: conf,
    );
  }

  void _sayTracked(String toSay) {
    final appearedAt = _tracker.lastAppearedAt;
    final parts = splitParts(toSay);
    if (parts.isEmpty) return;
    final text = parts.join(' ');
    // Répliques séparées seulement si tout le sous-titre est nouveau
    // (pas pour la fin d'un sous-titre « en direct » qui défile).
    final full = _tracker.lastWasFull;
    // Une seule voix pour tout le sous-titre : l'option « Une voix par
    // personnage » a été retirée le 02/12/2026 (« l'application a du mal à
    // suivre les dialogues »).
    final segments = [text];
    // Un sous-titre qui commence par un tiret ouvre une nouvelle réplique :
    // ce n'est jamais la suite de la phrase précédente.
    final dialogueStart = full && startsWithDialogue(toSay);
    // Langue reconnue sur le sous-titre entier, même si seule sa fin est dite.
    final whole = full ? text : splitParts(_tracker.lastFull).join(' ');
    // Sous-titre entier : ses mots et ses lectures servent à apprendre.
    final readings = full ? _tracker.lastReadings : const <OcrReading>[];
    // Image où ce sous-titre a été lu (mode caméra) : calculée seulement si
    // l'utilisateur signale « Mal lu ».
    final image = _frameImage, cam = _camera;
    final crop = _crop;
    final shot = s.screenSource || image == null || cam == null
        ? null
        : (
            image: image,
            camera: cam,
            orientation: _orientation,
            zone: Rect.fromLTRB(crop.ox, crop.oy, crop.ox + crop.vw, crop.oy + crop.vh),
          );
    final allReadings = [for (final r in _tracker.lastReadings) r.text];
    final learnId = _tracker.emitted;
    _speakChain = _speakChain
        .then((_) => _speakSubtitle(whole.isEmpty ? text : whole, segments,
            dialogueStart: dialogueStart,
            appearedAt: appearedAt,
            learnFrom: full ? (text: text, readings: readings, id: learnId) : null,
            shot: shot,
            readings: allReadings))
        .catchError((Object _) {});
  }

  // ------------------------------------------------- écran du téléphone

  (double, double) _screenBand(bool landscape) => landscape
      ? (s.screenTopLandscape, s.screenBottomLandscape)
      : (s.screenTop, s.screenBottom);

  void _onScreenFrame(ScreenFrame f) {
    if (!s.screenSource || _closed || (_reading && _paused)) return;
    _lastFixedTexts = const [];
    if (_locator != null) {
      _locScreenLandscape = f.landscape;
      _locator!.add([for (final l in f.lines) SeenLine(l.text, l.rect)]);
    }
    final (top, bottom) = _screenBand(f.landscape);
    final mirror = _screenMirror(f.landscape);
    // Toute la largeur ; l'autre ligne d'un sous-titre qui dépasse de la bande est lue aussi.
    final rects = [for (final l in f.lines) l.rect];
    final inIdx = linesInZone(rects, Rect.fromLTRB(0, top, 1, bottom)).toSet();
    final inZone = <ScreenLine>[
      for (var i = 0; i < f.lines.length; i++)
        if (inIdx.contains(i)) f.lines[i],
    ];
    final inMirror = <ScreenLine>[
      if (mirror != null)
        for (final i in linesInZone(rects, Rect.fromLTRB(0, mirror.$1, 1, mirror.$2)))
          if (!inIdx.contains(i)) f.lines[i],
    ];
    inZone.sort((a, b) => _byPosition(a.rect, b.rect));
    inMirror.sort((a, b) => _byPosition(a.rect, b.rect));
    final candidates = [...inZone, ...inMirror];
    final fixedIdx = s.ignoreStatic
        ? _staticFilter.update([for (final l in candidates) l.text])
        : const <int>{};
    final fixed = {for (final i in fixedIdx) candidates[i]};
    _lastFixedTexts = [for (final l in fixed) l.text];
    if (fixed.isNotEmpty) {
      inZone.removeWhere(fixed.contains);
      inMirror.removeWhere(fixed.contains);
    }
    // Seulement les sous-titres : menus de l'application, titres, commentaires écartés.
    SeenGeom geom(ScreenLine l) => SeenGeom(l.rect, l.text);
    final styleKey = 'screen|${f.landscape}';
    final realVisible =
        _realCount(f.lines.map((l) => l.text), [for (final l in f.lines) l.rect.center.dx]);
    final main = _onlySubtitles(inZone, geom,
        zone: Rect.fromLTRB(0, top, 1, bottom), visible: realVisible, key: styleKey);
    final ignored = {...main.ignored};
    final reasons = {...main.reasons};
    inZone
      ..clear()
      ..addAll(main.kept);
    if (inZone.isEmpty && inMirror.isNotEmpty && mirror != null) {
      final m = _onlySubtitles(inMirror, geom,
          zone: Rect.fromLTRB(0, mirror.$1, 1, mirror.$2),
          visible: realVisible, key: styleKey, needClean: true);
      ignored.addAll(m.ignored);
      reasons.addAll(m.reasons);
      inMirror
        ..clear()
        ..addAll(m.kept);
    }
    final fromMirror = inZone.isEmpty && inMirror.isNotEmpty;
    if (fromMirror) inZone.addAll(inMirror);
    final raw = inZone.map((l) => l.text).join(' / ');
    if (mounted) {
      setState(() {
        _screenBoxes = [
          for (final l in f.lines)
            DetectedBox(l.rect, inZone.contains(l),
                fixed: fixed.contains(l) || ignored.contains(l)),
        ];
        _screenBoxesLandscape = f.landscape;
        _diag = 'Écran du téléphone (${f.landscape ? 'paysage' : 'portrait'})\n'
            'Texte trouvé : ${f.lines.length} ligne(s), ${inZone.length} '
            '${fromMirror ? 'dans la zone du haut' : 'dans la zone'}'
            '${fixed.isEmpty ? '' : ', ${fixed.length} fixe(s) ignorée(s)'}'
            '${ignored.isEmpty ? '' : ', ${ignored.length} ignorée(s) : ${reasons.join(', ')}'}'
            '${_learnedDiag()}'
            '${raw.isEmpty ? '' : '\n« $raw »'}';
      });
    }
    if (_reading) {
      _onLines(inZone.map((l) => l.text).toList(), geoms: [for (final l in inZone) geom(l)]);
    }
  }

  Future<void> _setSource(String source) async {
    if (source == s.source) return;
    if (source == 'screen' && !Premium.instance.has(PlusFeature.screen)) {
      await openPlusScreen(context, reason: PlusFeature.screen);
      if (!mounted || !Premium.instance.has(PlusFeature.screen)) return;
    }
    if (_reading) await _stopReadingAsync();
    s.source = source;
    _tracker.reset();
    _staticFilter.reset();
    if (source == 'screen') {
      await _releaseCamera();
    } else {
      await _initCamera();
    }
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------ mode photo
  //
  // Au lieu du flux vidéo, on prend de vraies photos (mise au point et
  // exposition calculées par le téléphone, orientation gérée par le fichier).
  // Plus lent, mais indépendant du format des images du flux vidéo.

  void _startPhotoLoop() {
    final id = ++_photoLoopId;
    () async {
      while (!_closed && id == _photoLoopId) {
        final c = _controller;
        if (c == null || !c.value.isInitialized) break;
        final started = DateTime.now();
        if (!_busy) {
          _busy = true;
          try {
            final r = await _ocrPhoto(c);
            if (id == _photoLoopId && !_closed && mounted) {
              _handleResult(r.result, r.upright, r.info, r.ms);
            }
          } catch (e) {
            _setDiag('⚠ Mode photo : $e');
            await Future<void>.delayed(const Duration(seconds: 1));
          } finally {
            _busy = false;
          }
        }
        final wait = s.frameInterval - DateTime.now().difference(started);
        await Future<void>.delayed(
            wait.isNegative ? const Duration(milliseconds: 30) : wait);
      }
    }();
  }

  void _stopPhotoLoop() => _photoLoopId++;

  Future<({RecognizedText result, Size upright, String info, int ms})> _ocrPhoto(
      CameraController c) async {
    final started = DateTime.now();
    final shot = await c.takePicture();
    try {
      final bytes = await File(shot.path).readAsBytes();
      final result = await _recognizer.processImage(InputImage.fromFilePath(shot.path));
      final ms = DateTime.now().difference(started).inMilliseconds;
      final raw = jpegSize(bytes);
      Size upright;
      if (raw != null) {
        // L'image « à l'endroit » est en hauteur en portrait, en largeur en paysage.
        final long = math.max(raw.width, raw.height);
        final short = math.min(raw.width, raw.height);
        upright = _landscape ? Size(long, short) : Size(short, long);
      } else {
        final p = c.value.previewSize ?? const Size(1920, 1080);
        final long = math.max(p.width, p.height);
        final short = math.min(p.width, p.height);
        upright = _landscape ? Size(long, short) : Size(short, long);
      }
      final info = raw == null
          ? 'Photo (taille inconnue)'
          : 'Photo ${raw.width.toInt()}×${raw.height.toInt()}';
      return (result: result, upright: upright, info: info, ms: ms);
    } finally {
      try {
        File(shot.path).deleteSync();
      } catch (_) {}
    }
  }

  Future<void> _waitIdle() async {
    for (var i = 0; i < 60 && _busy; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// Bascule entre flux vidéo et mode photo selon le réglage.
  Future<void> _applyAnalysisMode() async {
    final c = _controller;
    if (c == null) return;
    _stopPhotoLoop();
    await _waitIdle();
    try {
      if (s.photoMode) {
        if (c.value.isStreamingImages) await c.stopImageStream();
        _startPhotoLoop();
      } else if (!c.value.isStreamingImages) {
        await c.startImageStream(_onFrame);
      }
    } catch (e) {
      _setDiag('⚠ Changement de mode : $e');
    }
  }

  /// Bouton « Tester sur une photo » : prend une photo, y cherche du texte
  /// et affiche tout ce qui a été trouvé.
  Future<void> _testPhoto() async {
    final c = _controller;
    if (c == null) return;
    HapticFeedback.selectionClick();
    _stopPhotoLoop();
    await _waitIdle();
    final wasStreaming = c.value.isStreamingImages;
    var title = "La photo a échoué";
    final details = <String>[];
    _busy = true;
    try {
      if (wasStreaming) await c.stopImageStream();
      final r = await _ocrPhoto(c);
      final found = _handleResult(r.result, r.upright, r.info, r.ms);
      title = found.all.isEmpty
          ? 'Aucun texte trouvé sur la photo'
          : '${found.all.length} ligne(s) trouvée(s), ${found.inZone.length} dans la bande jaune';
      for (final l in found.all) {
        details.add('${found.inZone.contains(l) ? '✅' : '🟧'} ${l.text}');
      }
      details.add('\n${r.info} · ${r.ms} ms');
    } catch (e) {
      title = 'La photo a échoué';
      details.add('$e');
    } finally {
      _busy = false;
    }
    if (!_closed && _controller == c) {
      try {
        if (s.photoMode) {
          _startPhotoLoop();
        } else if (wasStreaming) {
          await c.startImageStream(_onFrame);
        }
      } catch (_) {}
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Text(details.isEmpty
              ? 'Rapprochez-vous ou zoomez, évitez les reflets, puis réessayez.'
              : details.join('\n')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
  }

  // ------------------------------------------------------ voix et langue

  /// Voix principale d'une langue : celle choisie, sinon la plus naturelle
  /// (sans VoxLiso Plus : toujours la plus naturelle).
  TtsVoice? _primaryVoice(String lang) =>
      (_voicesUnlocked ? s.voiceFor(lang) : null) ?? _catalog.best(lang);

  /// Hauteur de la voix principale (sans VoxLiso Plus : normale).
  double _pitchFor(String lang) => _voicesUnlocked ? s.pitchFor(lang) : 1.0;

  /// Apparition du sous-titre en cours de lecture (délai affiché au diagnostic).
  DateTime? _appearedAt;

  /// Identifie la langue (mode Auto), traduit si demandé, puis dit le
  /// sous-titre : une voix par réplique dans les dialogues.
  Future<void> _speakSubtitle(String fullText, List<String> segments,
      {bool dialogueStart = false,
      DateTime? appearedAt,
      ({String text, List<OcrReading> readings, int id})? learnFrom,
      _Shot? shot,
      List<String> readings = const []}) async {
    _appearedAt = appearedAt;
    final readText = segments.join(' ');
    final changes = <String>[];
    final applied = <(String, String)>[];
    final before = _langDetector.current;
    final lang = s.autoLang
        ? await _langDetector.detect(fullText,
            currentShare: LanguageDecision.knownShare(fullText, _spell.loaded(before)))
        : s.lang;
    if (_closed || !_reading) return;
    final list = SpellFixer.languages.contains(lang) ? await _spell.load(lang) : null;
    // Ponctuation mal lue réparée (« Viensl » → « Viens! », « iQué » → « ¿Qué »,
    // « Oui,mais ») : c'est elle qui donne à la voix ses pauses et ses questions.
    if (list != null && s.learnWords && learnFrom != null && (!s.autoLang || before == lang)) {
      // Apprentissage sur le texte lu (avant correction). Pas quand la langue
      // vient de changer : la détection hésite peut-être, et ce serait
      // apprendre des mots d'une autre langue. Fait quand le sous-titre
      // disparaît, avec toutes ses lectures (07/12/2026).
      _setLearnTarget((id: learnFrom.id, text: learnFrom.text, lang: lang, list: list, readings: learnFrom.readings));
    }
    // Ponctuation mal lue (« Viensl » → « Viens! »), erreurs apprises, bouts de
    // phrase connus (« qu'est-ce qne tu fais » → « que »), puis mot par mot
    // (« corne » → « come ») : la même chaîne que le banc d'essai.
    final corrected = correctSegments(
      segments,
      lang: lang,
      dict: list,
      learner: s.learnWords ? _learner : null,
      phrases: list != null && s.spellFix ? _phrasesFor(lang) : null,
      spellFix: s.spellFix,
    );
    segments = corrected.segments;
    changes.addAll(corrected.changes);
    applied.addAll(corrected.applied);
    _aiStats.addSubtitle(said: segments.join(' '), lang: lang, dict: list, counts: corrected.counts);
    // Retenu pour un éventuel « Mal lu », et compté pour le taux d'erreur.
    _lastSaid = _SaidRecord(
      time: DateTime.now(),
      lang: lang,
      said: segments.join(' '),
      read: readText,
      readings: readings,
      changes: changes,
      applied: applied,
      shot: shot,
    );
    _misread?.countSaid(DateTime.now());
    if (s.autoLang && lang != before) {
      s.detectedLang = lang;
      if (isReadLanguage(lang)) {
        final ok = await _speech.isAvailable(languageFor(lang).ttsLocale);
        if (mounted && !_closed) setState(() => _voiceMissing = !ok);
      } else if (mounted && !_closed) {
        setState(() {}); // affiche la langue détectée
      }
    }

    final target = _targetFor(lang);
    if (target.isEmpty || target == lang) {
      // Pas de traduction : une éventuelle phrase en attente part d'abord.
      await _flushHeld();
      await _translateAndSay(lang, segments);
      return;
    }

    // Traduction en temps réel : pas de phrase retenue en attendant la suite
    // (jusqu'à 3,5 s de retard) ; chaque sous-titre est traduit tout de suite.
    if (s.liveTranslation) {
      await _flushHeld();
      await _translateAndSay(lang, segments);
      return;
    }

    // Traduction : une phrase coupée entre deux sous-titres est traduite en entier.
    final segs = List<String>.of(segments);
    var firstIndex = 0;
    final held = _held;
    if (held != null) {
      _heldTimer?.cancel();
      _held = null;
      if (held.lang == lang && !dialogueStart && segs.isNotEmpty) {
        segs[0] = SentenceJoiner.join(held.text, segs[0]);
        firstIndex = held.index;
      } else {
        await _translateAndSay(held.lang, [held.text]);
      }
    }
    // (longueur plafonnée : une phrase qui ne finit jamais n'est pas retenue sans fin)
    if (segs.isNotEmpty && segs.last.length < 220 && SentenceJoiner.isIncomplete(segs.last, lang)) {
      final index = firstIndex + segs.length - 1;
      _held = (text: segs.removeLast(), lang: lang, index: index);
      _heldTimer = Timer(_holdDelay, () {
        // Pas de suite à temps : le morceau est traduit seul.
        _speakChain = _speakChain.then((_) => _flushHeld()).catchError((Object _) {});
      });
    }
    if (segs.isEmpty) return;
    await _translateAndSay(lang, segs);
  }

  Future<void> _openMisreadLog() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final log = await MisreadLog.open(Directory('${dir.path}/mal-lu'));
      if (!_closed) _misread = log;
    } catch (_) {}
  }

  /// « Mal lu » : note le dernier sous-titre dit (texte, lectures, corrections,
  /// image de l'écran en mode caméra) et confirme à voix haute, pour qu'on
  /// puisse s'en servir sans regarder l'écran.
  Future<void> _reportMisread() async {
    HapticFeedback.mediumImpact();
    final last = _lastSaid;
    void tell(String m) => _speech.say(m, locale: 'fr-FR', voice: _primaryVoice('fr'));
    if (last == null) {
      tell('Rien à signaler pour le moment.');
      return;
    }
    if (identical(last, _lastReported)) {
      tell('Déjà signalé.');
      return;
    }
    _lastReported = last;
    tell('Noté : mal lu.');
    _aiStats.markMisread();
    Uint8List? png;
    String? name;
    final shot = last.shot;
    if (shot != null) {
      try {
        final g = zoneSnapshot(shot.image, shot.camera, shot.orientation, shot.zone, maxSide: 1000);
        if (g != null) {
          png = encodeGrayPng(g.width, g.height, g.pixels);
          name = 'mal-lu-${last.time.millisecondsSinceEpoch}.png';
        }
      } catch (_) {}
    }
    final report = MisreadReport(
      time: last.time,
      lang: last.lang,
      mode: s.screenSource ? 'screen' : 'camera',
      said: last.said,
      read: last.read,
      readings: last.readings,
      changes: last.changes,
      image: png == null ? null : name,
      app: kAppVersion,
    );
    var log = _misread;
    if (log == null) {
      await _openMisreadLog();
      log = _misread;
    }
    try {
      await log?.add(report, png: png);
    } catch (_) {}
    // L'IA en tient compte : les mots appris et les erreurs apprises de ce
    // sous-titre perdent de leur confiance.
    if (s.learnWords) {
      _learner.penalize(last.lang, last.said, applied: last.applied);
      _saveLearned();
    }
    if (mounted) setState(() {});
  }

  /// Demande, une seule fois, l'accord pour partager les mots appris. Pas
  /// pendant une lecture : la question attend alors l'ouverture suivante.
  Future<void> _askShareWords() async {
    if (_closed || !mounted || _reading) return;
    if (!shouldAskShareWords(
        asked: s.shareWordsAsked, learnWords: s.learnWords, sharing: s.shareWordsOnline)) {
      return;
    }
    s.shareWordsAsked = true;
    _announce('$kShareWordsTitle Choisissez Oui, partager, ou Non merci.');
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text(kShareWordsTitle),
        content: const SingleChildScrollView(child: Text(kShareWordsExplanation)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Non merci')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Oui, partager')),
        ],
      ),
    );
    if (ok != true || _closed) return;
    s.shareWordsOnline = true;
    _wordSync.run(force: true);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Merci ! Vos mots confirmés seront partagés une fois par jour. '
              'Vous pouvez arrêter dans les Réglages.')));
    }
  }

  /// Sous-titre dit, en attente de ses dernières lectures pour apprendre.
  ({int id, String text, String lang, WordList list, List<OcrReading> readings})? _learnTarget;

  /// Lectures des sous-titres finis avant d'avoir été dits (la voix est en
  /// retard sur l'écran) : par numéro de sous-titre.
  final Map<int, List<OcrReading>> _finishedReadings = {};

  void _setLearnTarget(({int id, String text, String lang, WordList list, List<OcrReading> readings}) t) {
    _flushLearn();
    _learnTarget = t;
    final done = _finishedReadings.remove(t.id);
    if (done != null) _flushLearn(done);
  }

  /// Sous-titres disparus de l'écran : on apprend avec toutes leurs lectures.
  void _takeFinished() {
    for (final f in _tracker.takeFinished()) {
      if (_learnTarget?.id == f.id) {
        _flushLearn(f.readings);
      } else {
        _finishedReadings[f.id] = f.readings;
        while (_finishedReadings.length > 6) {
          _finishedReadings.remove(_finishedReadings.keys.first);
        }
      }
    }
  }

  /// Apprend le sous-titre en attente, avec [readings] si elles sont plus nombreuses.
  void _flushLearn([List<OcrReading>? readings]) {
    final t = _learnTarget;
    if (t == null) return;
    _learnTarget = null;
    final all = readings != null && readings.length >= t.readings.length ? readings : t.readings;
    _learn(t.lang, t.text, all, t.list);
  }

  /// Apprend les mots d'un sous-titre dit ; enregistré au plus toutes les 30 s.
  void _learn(String lang, String text, List<OcrReading> readings, WordList list) {
    final learned = _learner.observe(lang, text, dict: list, readings: readings);
    if (learned.isNotEmpty) _lastLearned = learned.last;
    _learnSaveTimer ??= Timer(const Duration(seconds: 30), _saveLearned);
  }

  void _saveLearned() {
    _learnSaveTimer?.cancel();
    _learnSaveTimer = null;
    s.learnedWordsJson = _learner.toJson();
  }

  /// Ligne du diagnostic : ce qui a été appris dans la langue en cours.
  String _learnedDiag() {
    if (!s.learnWords) return '';
    final lang = s.autoLang ? _langDetector.current : s.lang;
    final words = _learner.wordCount(lang), fixes = _learner.fixCountOf(lang);
    if (words == 0 && fixes == 0) return '';
    final unsure = _learner.provisionalCount(lang);
    return '\nAppris : $words mot(s)${unsure == 0 ? '' : ' dont $unsure à confirmer'}, '
        '$fixes erreur(s) de lecture'
        '${_lastLearned.isEmpty ? '' : ' (dernier : « $_lastLearned »)'}';
  }

  /// Langue dans laquelle lire un sous-titre de langue [lang] ('' = pas de traduction) :
  /// celle choisie dans « Traduction » ; sinon, une langue autre que
  /// fr/de/es/it/en/pt (néerlandais, polonais…) est traduite automatiquement.
  /// Sans VoxLiso Plus, pas de traduction : lecture dans la langue d'origine.
  String _targetFor(String lang) {
    // Traduction désactivée pour l'instant : chaque sous-titre est lu tel quel.
    if (!kTranslationEnabled) return '';
    if (!Premium.instance.has(PlusFeature.translation)) return '';
    var target = s.translateTo;
    // Langue non cochée dans « Langues des sous-titres » : traduite.
    if (target.isEmpty && !s.readLanguages.contains(lang)) target = s.autoTranslateTo;
    return target;
  }

  /// Traduit et dit la phrase en attente (délai écoulé, ou avant une autre lecture).
  Future<void> _flushHeld() async {
    final h = _held;
    if (h == null) return;
    _heldTimer?.cancel();
    _held = null;
    if (_closed || !_reading) return;
    await _translateAndSay(h.lang, [h.text]);
  }

  /// Traduit si besoin puis dit les répliques [segments] (langue [lang]).
  Future<void> _translateAndSay(String lang, List<String> segments) async {
    if (_closed || !_reading || segments.isEmpty) return;
    final appearedAt = _appearedAt;
    _appearedAt = null;
    final gen = _sayGen;
    final target = _targetFor(lang);
    final live = s.liveTranslation;
    Future<TranslationResult?>? pending;
    if (target.isNotEmpty && target != lang) {
      pending = live
          ? _translator.translateLive(segments, lang, target)
          : _translator.translateAll(segments, lang, target);
    }
    _sayChain = _sayChain
        .then((_) => _sayTranslated(lang, segments, target, pending, appearedAt, gen))
        .catchError((Object _) {});
    // En temps réel, le sous-titre suivant n'attend pas cette traduction.
    if (!live) await _sayChain;
  }

  /// Dit [segments] (langue [lang]), traduits par [pending] s'il y en a une.
  Future<void> _sayTranslated(String lang, List<String> segments, String target,
      Future<TranslationResult?>? pending, DateTime? appearedAt, int gen) async {
    if (_closed || !_reading || gen != _sayGen) return;
    var speakLang = lang;
    var out = segments;
    String? warning;
    if (pending != null) {
      final result = await pending;
      if (result != null) {
        out = result.texts;
        speakLang = target;
        _translationEngine = result.engine;
        // DeepL ou Azure réglé mais indisponible (quota, réseau) : on le signale,
        // la lecture continue avec le traducteur du téléphone ou ML Kit.
        if (result.engine != 'DeepL' && result.engine != 'Azure') {
          warning = (s.effectiveDeeplKey.isNotEmpty ? _translator.deeplError : null) ??
              (s.effectiveAzureKey.isNotEmpty ? _translator.azureError : null);
        }
      } else if (_translator.autoDownloading.isNotEmpty) {
        warning = 'Téléchargement de ${_translator.autoDownloading.map(languageName).join(' et ')} '
            'pour la traduction (en Wi-Fi). En attendant : lecture dans la langue d\'origine.';
      } else {
        warning = _translator.deeplError ??
            _translator.azureError ??
            'Traduction impossible : téléchargez ${languageName(lang)} et '
                '${languageName(target)} dans les réglages (section Traduction).';
      }
    }
    if (_closed || !_reading || gen != _sayGen || _paused) return;

    // Langue lue par une voix (fr/de/es/it/en/pt) : sa voix ; autre langue non
    // traduite : la voix du téléphone pour cette langue, si elle existe.
    final locale = isReadLanguage(speakLang) ? languageFor(speakLang).ttsLocale : speakLang;
    final first = _primaryVoice(speakLang);
    _speech.sayAll([
      for (var i = 0; i < out.length; i++)
        Utterance(
          // Texte préparé pour la voix (majuscules, nom du personnage…) ;
          // l'historique garde le texte lu à l'écran.
          speakableText(out[i], lang: speakLang),
          locale: locale,
          voice: first,
          pitch: _pitchFor(speakLang),
        ),
    ], appearedAt: appearedAt);
    if (s.largeMode) HapticFeedback.lightImpact();
    _history.add(HistoryEntry(
      time: DateTime.now(),
      text: out.join(' '),
      lang: speakLang,
      original: speakLang != lang ? segments.join(' ') : '',
      originalLang: speakLang != lang ? lang : '',
    ));
    s.historyJson = _history.encode();
    if (mounted && !_closed) {
      setState(() {
        _lastSpoken = out.join(' ');
        _lastOriginal = speakLang != lang ? segments.join(' ') : '';
        _translateWarning = warning;
      });
    }
  }

  // ------------------------------------------------ repérage automatique

  /// Observe l'écran quelques secondes et place la zone sur le texte qui change.
  Future<void> _startLocate() async {
    if (_locator != null) return;
    if (!Premium.instance.has(PlusFeature.locator)) {
      await openPlusScreen(context, reason: PlusFeature.locator);
      if (!mounted || !Premium.instance.has(PlusFeature.locator)) return;
    }
    if (s.screenSource && !_reading) {
      await _toggleReading();
      if (!_reading) return;
    }
    _undim();
    setState(() {
      _locator = SubtitleLocator();
      _locSeconds = 0;
    });
    _announce('Repérage des sous-titres');
    _locTimer?.cancel();
    _locTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      final loc = _locator;
      if (!mounted || _closed || loc == null) {
        t.cancel();
        return;
      }
      _locSeconds++;
      final enough = _locSeconds >= 5 && loc.frames >= 10 && loc.distinctChanging >= 3;
      final limit = s.screenSource ? 30 : 12;
      if (enough || _locSeconds >= limit) {
        t.cancel();
        _finishLocate();
      } else {
        setState(() {});
      }
    });
  }

  void _cancelLocate() {
    _locTimer?.cancel();
    setState(() => _locator = null);
  }

  void _finishLocate() {
    final loc = _locator;
    if (loc == null) return;
    final z = loc.result();
    setState(() => _locator = null);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (z == null) {
      messenger?.showSnackBar(const SnackBar(
        duration: Duration(seconds: 8),
        content: Text('Aucun sous-titre repéré. Lancez un passage où les sous-titres '
            'défilent, gardez le téléphone immobile et réessayez.'),
      ));
      _announce('Aucun sous-titre repéré');
      return;
    }
    setState(() {
      if (s.screenSource) {
        _screenEditLandscape = _locScreenLandscape;
        if (_locScreenLandscape) {
          s.screenTopLandscape = z.top;
          s.screenBottomLandscape = z.bottom;
        } else {
          s.screenTop = z.top;
          s.screenBottom = z.bottom;
        }
      } else {
        _setRoi(z.top, z.bottom);
        s.roiLeft = z.left;
        s.roiRight = z.right;
      }
    });
    messenger?.showSnackBar(SnackBar(
      duration: const Duration(seconds: 8),
      content: Text('Zone placée sur les sous-titres (${z.subtitles} sous-titre(s) observé(s)). '
          'Ajustez-la avec les poignées si besoin.'),
    ));
    _announce('Zone placée sur les sous-titres');
  }

  Widget _buildLocateButton() {
    final running = _locator != null;
    final locked = !Premium.instance.has(PlusFeature.locator);
    final limit = s.screenSource ? 30 : 12;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      OutlinedButton.icon(
        onPressed: running ? _cancelLocate : _startLocate,
        icon: Icon(running
            ? Icons.close
            : locked
                ? Icons.lock_outline
                : Icons.center_focus_strong),
        label: Text(running
            ? 'Repérage… $_locSeconds s (toucher pour annuler)'
            : locked
                ? 'Repérer les sous-titres (VoxLiso Plus)'
                : 'Repérer les sous-titres'),
      ),
      if (running) ...[
        const SizedBox(height: 4),
        LinearProgressIndicator(value: (_locSeconds / limit).clamp(0.0, 1.0).toDouble()),
        const SizedBox(height: 2),
        Text(
          s.screenSource
              ? 'Ouvrez votre vidéo avec les sous-titres : la zone sera placée toute seule.'
              : 'Gardez le téléphone immobile, avec des sous-titres à l\'écran.',
          style: Theme.of(context).textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
      ],
    ]);
  }

  // ------------------------------------------------------- écran noir

  /// Écran noir activé dans les réglages (fonction VoxLiso Plus).
  bool get _blackScreenOn => s.blackScreen && Premium.instance.has(PlusFeature.blackScreen);

  /// Programme l'écran noir après quelques secondes sans toucher l'écran.
  void _scheduleDim() {
    _dimTimer?.cancel();
    if (!_reading || !_blackScreenOn || s.screenSource) return;
    _dimTimer = Timer(_dimDelay, () {
      if (!mounted || _closed || !_reading || !_blackScreenOn) return;
      setState(() => _dimmed = true);
      SystemBridge.setBrightness(0.01);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    });
  }

  /// Rallume l'écran (toucher), puis le réassombrit plus tard.
  void _wake() {
    if (_dimmed) {
      setState(() => _dimmed = false);
      SystemBridge.setBrightness(-1);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    _scheduleDim();
  }

  /// Fin de l'écran noir (lecture arrêtée, application en arrière-plan).
  void _undim() {
    _dimTimer?.cancel();
    if (!_dimmed) return;
    _dimmed = false;
    SystemBridge.setBrightness(-1);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    if (mounted && !_closed) setState(() {});
  }

  Widget _buildDimmed() {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Semantics(
        button: true,
        label: 'Lecture des sous-titres en cours. Touchez pour rallumer l\'écran.',
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _wake,
          child: const SizedBox.expand(
            child: Center(
              child: Text(
                'VoxLiso lit les sous-titres\nTouchez l\'écran pour l\'afficher',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF2B2B2B), fontSize: 14),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------- mises à jour

  /// Au démarrage : au plus une vérification toutes les 6 heures. La version
  /// trouvée allume une pastille sur le bouton de mise à jour, en haut à gauche
  /// de l'écran principal (21/12/2026), et reste proposée dans les réglages.
  Future<void> _autoCheckUpdate() async {
    if (!Updater.supported) return;
    await Updater.cleanUp(s); // APK de la mise à jour déjà installée : effacé
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - s.lastUpdateCheck < const Duration(hours: 6).inMilliseconds) return;
    try {
      final info = await Updater.check();
      s.lastUpdateCheck = now;
      if (info != null && mounted) setState(() => _update = info);
    } catch (_) {}
  }

  /// Bouton de mise à jour de l'écran principal, en haut à gauche (demande du
  /// 21/12/2026 : « mets le bouton mise à jour en première page en haut à
  /// gauche » ; du 23/11 au 21/12 il n'était que dans les réglages). Version
  /// déjà trouvée : la mise à jour se lance. Sinon : recherche, puis « VoxLiso
  /// est à jour » ou la version trouvée avec « Mettre à jour ».
  bool _checkingUpdate = false;

  Future<void> _onUpdateButton() async {
    final known = _update;
    if (known != null) {
      _runUpdate(known);
      return;
    }
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(const SnackBar(content: Text('Recherche d\'une mise à jour…')));
    final result = await _manualCheckUpdate();
    if (!mounted) return;
    setState(() => _checkingUpdate = false);
    messenger.hideCurrentSnackBar();
    _announce(result.message);
    final found = result.update;
    if (found == null) {
      messenger.showSnackBar(SnackBar(content: Text(result.message)));
      return;
    }
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mise à jour'),
        content: Text('${result.message} Vous avez la version $kAppVersion.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Plus tard')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Mettre à jour vers la ${found.version}'),
          ),
        ],
      ),
    );
    if (go == true && mounted) _runUpdate(found);
  }

  Widget _buildUpdateButton() {
    final found = _update;
    return IconButton(
      tooltip: found != null ? 'Mettre à jour vers la version ${found.version}' : 'Rechercher une mise à jour',
      onPressed: _checkingUpdate ? null : _onUpdateButton,
      icon: _checkingUpdate
          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
          : Badge(
              isLabelVisible: found != null,
              smallSize: 10,
              child: const Icon(Icons.system_update),
            ),
    );
  }

  /// Bouton « Rechercher une mise à jour » des réglages : message à afficher
  /// et version trouvée (bouton « Mettre à jour » juste en dessous).
  Future<UpdateCheck> _manualCheckUpdate() async {
    if (!Updater.supported) {
      return (message: 'Mises à jour automatiques indisponibles sur cet appareil.', update: null);
    }
    try {
      final info = await Updater.check();
      s.lastUpdateCheck = DateTime.now().millisecondsSinceEpoch;
      _update = info;
      if (info == null) return (message: 'VoxLiso est à jour (version $kAppVersion).', update: null);
      return (message: 'Version ${info.version} disponible.', update: info);
    } catch (_) {
      return (message: 'Impossible de joindre GitHub : vérifiez la connexion internet.', update: _update);
    }
  }

  /// Téléchargement de mise à jour en cours (une seule fois à la fois).
  bool _updating = false;

  Future<void> _runUpdate(UpdateInfo info) async {
    if (_updating) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Téléchargement déjà en cours : voir la notification d\'Android.')));
      return;
    }
    _updating = true;
    try {
      await _downloadAndInstall(info);
    } finally {
      _updating = false;
    }
  }

  Future<void> _downloadAndInstall(UpdateInfo info) async {
    final progress = ValueNotifier<(double?, String)>((null, 'Téléchargement…'));
    var dialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text('Mise à jour vers ${info.version}'),
        content: ValueListenableBuilder<(double?, String)>(
          valueListenable: progress,
          builder: (context, v, child) => Column(mainAxisSize: MainAxisSize.min, children: [
            LinearProgressIndicator(value: v.$1),
            const SizedBox(height: 12),
            Text(v.$2),
            const SizedBox(height: 8),
            Text(
              'Le téléchargement continue écran éteint ou si vous quittez VoxLiso '
              '(progression dans les notifications).',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () {
              dialogOpen = false;
              Navigator.of(ctx).pop();
            },
            child: const Text('Masquer'),
          ),
        ],
      ),
    ).then((_) => dialogOpen = false);
    String? path;
    try {
      path = await Updater.download(info, s, (p, text) => progress.value = (p, text));
    } catch (_) {}
    if (!mounted) return;
    if (dialogOpen) {
      dialogOpen = false;
      Navigator.of(context, rootNavigator: true).pop();
    }
    final messenger = ScaffoldMessenger.of(context);
    final browser = SnackBarAction(
      label: 'Navigateur',
      onPressed: () => SystemBridge.openUrl(info.url),
    );
    if (path == null) {
      messenger.showSnackBar(SnackBar(
        content: const Text('Téléchargement impossible : vérifiez la connexion internet.'),
        action: browser,
      ));
      return;
    }
    // Android demande de confirmer l'installation : seulement avec VoxLiso à l'écran
    // (si le téléchargement s'est fini écran éteint, on attend le retour dans l'application).
    await _untilVisible();
    if (!mounted) return;
    final ok = await Updater.install(path);
    if (!mounted) return;
    setState(() => _update = null);
    messenger.showSnackBar(SnackBar(
      duration: const Duration(seconds: 8),
      content: Text(ok
          ? 'Android va demander de confirmer la mise à jour. La première fois, '
              'autorisez VoxLiso à installer des applications, puis revenez.'
          : 'Installation impossible depuis VoxLiso : ouvrez le fichier dans le navigateur.'),
      action: ok ? null : browser,
    ));
  }

  /// Attend que VoxLiso soit au premier plan, écran allumé.
  Future<void> _untilVisible() async {
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) return;
    final done = Completer<void>();
    final listener = AppLifecycleListener(onResume: () {
      if (!done.isCompleted) done.complete();
    });
    await done.future;
    listener.dispose();
  }

  /// Redit une phrase (historique ou bouton « Répéter »).
  void _replay(HistoryEntry e) {
    _speech.say(
      speakableText(e.text, lang: e.lang),
      locale: isReadLanguage(e.lang) ? languageFor(e.lang).ttsLocale : e.lang,
      voice: _primaryVoice(e.lang),
      pitch: _pitchFor(e.lang),
    );
  }

  Future<void> _openHistory() async {
    // Historique : VoxLiso Plus (les phrases sont gardées quand même, elles
    // apparaissent dès l'achat).
    if (!Premium.instance.has(PlusFeature.history)) {
      await openPlusScreen(context, reason: PlusFeature.history);
      if (!mounted || !Premium.instance.has(PlusFeature.history)) return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => HistoryScreen(
        history: _history,
        large: s.largeMode,
        onReplay: _replay,
        onChanged: () => s.historyJson = _history.encode(),
      ),
    ));
    if (mounted) setState(() {});
  }

  Future<void> _openTutorial() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (ctx) => TutorialScreen(settings: s, onDone: () => Navigator.of(ctx).pop()),
    ));
    if (mounted) setState(() {});
  }

  /// Annonce vocale en mode grands boutons (en français, langue de l'interface).
  void _announce(String message) {
    if (!s.largeMode) return;
    _speech.say(message, locale: 'fr-FR', voice: _primaryVoice('fr'));
  }

  // ----------------------------------------------- zone sans glisser

  (double, double) get _zone => s.screenSource
      ? _screenBand(_screenEditLandscape)
      : (_roiTop, _roiBottom);

  void _setZone(double top, double bottom) {
    if (!s.screenSource) {
      _setRoi(top, bottom);
    } else if (_screenEditLandscape) {
      s.screenTopLandscape = top;
      s.screenBottomLandscape = bottom;
    } else {
      s.screenTop = top;
      s.screenBottom = bottom;
    }
  }

  /// Boutons « Monter / Descendre / Agrandir / Réduire » (TalkBack, malvoyants).
  /// Plus étroite / plus large (caméra) : rapproche ou écarte les bords gauche et droit.
  void _widenZone(double delta) {
    var l = s.roiLeft - delta / 2;
    var r = s.roiRight + delta / 2;
    if (r - l < 0.2) {
      final mid = (l + r) / 2;
      l = mid - 0.1;
      r = mid + 0.1;
    }
    l = l.clamp(0.0, 0.8).toDouble();
    r = r.clamp(l + 0.2, 1.0).toDouble();
    HapticFeedback.selectionClick();
    setState(() {
      s.roiLeft = l;
      s.roiRight = r;
    });
    _announce('Zone de ${(l * 100).round()} à ${(r * 100).round()} pour cent en largeur');
  }

  void _nudgeZone({double move = 0, double grow = 0}) {
    var (top, bottom) = _zone;
    top += move - grow / 2;
    bottom += move + grow / 2;
    if (bottom - top < 0.08) {
      final mid = (top + bottom) / 2;
      top = mid - 0.04;
      bottom = mid + 0.04;
    }
    if (top < 0) {
      bottom -= top;
      top = 0;
    }
    if (bottom > 1) {
      top -= bottom - 1;
      bottom = 1;
    }
    top = top.clamp(0.0, 0.92).toDouble();
    bottom = bottom.clamp(top + 0.08, 1.0).toDouble();
    HapticFeedback.selectionClick();
    setState(() => _setZone(top, bottom));
    _announce('Zone de ${(top * 100).round()} à ${(bottom * 100).round()} pour cent');
  }

  void _setDiag(String text) {
    if (mounted && !_closed) setState(() => _diag = text);
  }

  // ---------------------------------------------------------- commandes

  Future<void> _toggleReading() async {
    HapticFeedback.mediumImpact();
    if (_reading) {
      await _stopReadingAsync();
      _announce('Lecture arrêtée');
      return;
    }
    _tracker
      ..stableFrames = s.stableFrames
      ..fastClean = s.reactivity < 2
      ..reset();
    if (s.screenSource) {
      final ok = await _screen.start();
      if (!mounted) return;
      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text("Capture de l'écran refusée : la lecture ne peut pas démarrer."),
        ));
        return;
      }
      setState(() {
        _reading = true;
        _smallTold = false;
        _speech.pace.reset(); // nouveau film : son rythme est réappris
        _lineHeights.clear();
        _paused = false;
      });
      _startAiSession();
      SystemBridge.setReadingState('reading', screen: true);
      _warnNoHeadphones();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        duration: Duration(seconds: 6),
        content: Text('Ouvrez maintenant votre vidéo (YouTube, navigateur…) avec les '
            'sous-titres activés. Pour arrêter : notification VoxLiso > Arrêter.'),
      ));
      _announce('Lecture démarrée. Ouvrez maintenant votre vidéo.');
    } else {
      WakelockPlus.enable();
      setState(() {
        _reading = true;
        _smallTold = false;
        _speech.pace.reset(); // nouveau film : son rythme est réappris
        _lineHeights.clear();
        _paused = false;
      });
      _startAiSession();
      SystemBridge.setReadingState('reading', screen: false);
      _warnNoHeadphones();
      _announce('Lecture démarrée');
      _scheduleDim();
    }
  }

  void _stopReading() {
    _stopReadingAsync();
  }

  Future<void> _stopReadingAsync() async {
    if (!_reading) return;
    _undim();
    _heldTimer?.cancel();
    _held = null;
    _sayGen++; // traductions encore en route : pas dites
    if (mounted && !_closed) {
      setState(() {
        _reading = false;
        _paused = false;
      });
    } else {
      _paused = false;
    }
    SystemBridge.setReadingState('off', screen: s.screenSource);
    _speech.stop();
    WakelockPlus.disable();
    try {
      _tracker.finishCurrent();
      _takeFinished();
      _flushLearn();
      _finishedReadings.clear();
      if (_learnSaveTimer != null) _saveLearned();
      _misread?.save();
    } finally {
      // Le film est enregistré même si l'apprentissage échoue (19/12/2026,
      // « aucun film depuis le 14/12 »).
      _endAiSession();
    }
    if (s.screenSource) await _screen.stop();
  }

  // ------------------------------------------- pause, écouteurs, profils

  void _onReadingAction(String action) {
    switch (action) {
      case 'pause':
        _pause();
      case 'resume':
        _resume();
      case 'misread':
        _reportMisread();
      case 'stop':
        if (_reading) {
          _stopReadingAsync();
          _announce('Lecture arrêtée');
        }
    }
  }

  /// Pause : plus d'analyse ni de voix, mais la caméra ou la capture de
  /// l'écran restent prêtes (pas de nouvelle autorisation à la reprise).
  void _pause() {
    if (!_reading || _paused) return;
    setState(() => _paused = true);
    _speech.stop();
    _tracker.reset();
    _heldTimer?.cancel();
    _held = null;
    _sayGen++;
    _undim();
    SystemBridge.setReadingState('paused', screen: s.screenSource);
    _announce('Lecture en pause');
  }

  void _resume() {
    if (!_reading || !_paused) return;
    setState(() => _paused = false);
    _tracker.reset();
    SystemBridge.setReadingState('reading', screen: s.screenSource);
    _announce('Lecture reprise');
    if (!s.screenSource) _scheduleDim();
  }

  void _applyMute() {
    _speech.muted = s.headphonesOnly && !_headphones;
  }

  void _onHeadphones(bool connected) {
    if (!mounted || _closed) return;
    final wasMuted = _speech.muted;
    setState(() => _headphones = connected);
    _applyMute();
    if (!s.headphonesOnly) return;
    if (!wasMuted && _speech.muted) {
      _speech.stop();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Écouteurs déconnectés : voix coupée jusqu\'à leur retour.'),
      ));
    } else if (wasMuted && !_speech.muted && _reading) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Écouteurs connectés : la voix reprend.'),
      ));
    }
  }

  void _warnNoHeadphones() {
    if (!s.headphonesOnly || _headphones || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      duration: Duration(seconds: 6),
      content: Text('Aucun écouteur connecté : la voix restera coupée jusqu\'à ce que vous '
          'les connectiez (réglage « Voix seulement dans les écouteurs »).'),
    ));
  }

  List<ZoneProfile> get _profiles => decodeProfiles(s.zoneProfilesJson);

  bool _isCurrent(ZoneProfile p) => p.matches(
        top: _roiTop,
        bottom: _roiBottom,
        left: s.roiLeft,
        right: s.roiRight,
        zoom: _zoom,
        exposure: _exposureManual ? _exposure : 0,
      );

  /// Profils de zone : une puce par profil (un toucher = zone, zoom et
  /// luminosité retrouvés ; appui long = supprimer), et « Enregistrer ».
  Widget _buildProfiles() {
    final profiles = _profiles;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      alignment: WrapAlignment.center,
      children: [
        for (final p in profiles)
          GestureDetector(
            onLongPress: () => _deleteProfile(p),
            child: Tooltip(
              message: 'Toucher : retrouver la zone, le zoom et la luminosité. '
                  'Appui long : supprimer.',
              child: ChoiceChip(
                avatar: const Icon(Icons.bookmark_outline, size: 18),
                label: Text(p.name),
                selected: _isCurrent(p),
                showCheckmark: false,
                onSelected: (_) => _applyProfile(p),
              ),
            ),
          ),
        ActionChip(
          avatar: const Icon(Icons.bookmark_add_outlined, size: 18),
          label: Text(profiles.isEmpty ? 'Enregistrer cette zone' : 'Enregistrer'),
          onPressed: _saveProfile,
        ),
      ],
    );
  }

  Future<void> _applyProfile(ZoneProfile p) async {
    HapticFeedback.selectionClick();
    setState(() {
      _setRoi(p.top, p.bottom);
      s.roiLeft = p.left;
      s.roiRight = p.right;
    });
    _tracker.reset();
    if (_maxZoom > _minZoom) await _setZoom(p.zoom.clamp(_minZoom, _maxZoom).toDouble());
    if (_maxExposure > _minExposure) {
      // Profil avec une luminosité choisie : réglage à la main ; 0 : automatique.
      _exposureManual = p.exposure.abs() >= 0.05;
      _exposureGuide.reset();
      await _setExposure(p.exposure.clamp(_minExposure, _maxExposure).toDouble());
    }
    _announce('Profil ${p.name}');
  }

  Future<void> _saveProfile() async {
    final suggestions = ['Télé du salon', 'Ordinateur', 'Télé de la chambre'];
    final existing = {for (final p in _profiles) p.name.toLowerCase()};
    final controller = TextEditingController(
      text: suggestions.firstWhere((x) => !existing.contains(x.toLowerCase()), orElse: () => ''),
    );
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Enregistrer cette zone'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('La zone jaune, le zoom et la luminosité seront retrouvés d\'un toucher.'),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Nom', hintText: 'Ex. : Télé du salon'),
            onSubmitted: (v) => Navigator.of(context).pop(v),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Annuler')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    final n = name?.trim() ?? '';
    if (n.isEmpty || !mounted) return;
    final p = ZoneProfile(
      name: n,
      top: _roiTop,
      bottom: _roiBottom,
      left: s.roiLeft,
      right: s.roiRight,
      zoom: _zoom,
      exposure: _exposureManual ? _exposure : 0,
    );
    setState(() => s.zoneProfilesJson = encodeProfiles(upsertProfile(_profiles, p)));
    _announce('Profil $n enregistré');
  }

  Future<void> _deleteProfile(ZoneProfile p) async {
    HapticFeedback.mediumImpact();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Supprimer « ${p.name} » ?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => s.zoneProfilesJson = encodeProfiles(removeProfile(_profiles, p.name)));
  }

  Future<void> _setLanguage(String code) async {
    s.lang = code;
    // Chinois, japonais, coréen : leur moteur de reconnaissance (qui lit aussi le latin).
    if (code != 'auto') s.ocrScript = languageFor(code).script;
    _applyScript();
    _tracker.reset();
    setState(() {});
    await _applyVoice();
  }

  /// Langue du téléphone : le 2e bouton de la barre de langue, à côté de
  /// « Auto » (demande du 25/11/2026).
  SubtitleLanguage get _phoneLang =>
      phoneLanguage(WidgetsBinding.instance.platformDispatcher.locale.toLanguageTag());

  static TextRecognitionScript _mlkitScript(SubtitleScript script) => switch (script) {
        SubtitleScript.latin => TextRecognitionScript.latin,
        SubtitleScript.chinese => TextRecognitionScript.chinese,
        SubtitleScript.japanese => TextRecognitionScript.japanese,
        SubtitleScript.korean => TextRecognitionScript.korean,
      };

  /// Applique l'écriture des sous-titres choisie : autre moteur de reconnaissance
  /// (caméra et écran du téléphone) si elle a changé.
  void _applyScript() {
    final want = s.ocrScript;
    _screen.setScript(want.name);
    if (want == _script) return;
    final old = _recognizer;
    _recognizer = TextRecognizer(script: _mlkitScript(want));
    _script = want;
    _tracker.reset();
    // L'ancien moteur lit peut-être encore une image : fermé un peu plus tard.
    Future<void>.delayed(const Duration(seconds: 2), old.close);
  }

  Future<void> _setZoom(double z) async {
    // Le zoom change la taille des sous-titres : on la remesure.
    if ((z - _zoom).abs() > 0.05) _lineHeights.clear();
    setState(() => _zoom = z);
    try {
      await _controller?.setZoomLevel(z);
    } catch (_) {}
  }

  Future<void> _setExposure(double v) async {
    setState(() => _exposure = v);
    try {
      await _controller?.setExposureOffset(v);
    } catch (_) {}
  }

  /// Niveau à bulle : accéléromètre (≈ 15 mesures par seconde).
  void _startLevel() {
    _accelSub ??= accelerometerEventStream(samplingPeriod: const Duration(milliseconds: 66))
        .listen(_onAccel, onError: (_) {}, cancelOnError: true);
  }

  void _onAccel(AccelerometerEvent e) {
    if (!s.levelBubble || s.screenSource || _paused) return;
    final f = _levelFilter.add(e.x, e.y, e.z);
    if (isFlat(f.x, f.y, f.z)) {
      _roll.value = null;
      _levelBandNow = null;
      return;
    }
    final roll = (rollDegrees(f.x, f.y, _orientation) * 10).round() / 10;
    if (_roll.value != roll) _roll.value = roll;
    final band = levelBand(roll);
    final now = DateTime.now();
    if (band != _levelBandNow) {
      // Devient droit : une vibration (on sait sans regarder qu'il faut s'arrêter).
      if (band == 0 && _levelBandNow != null) HapticFeedback.mediumImpact();
      _levelBandNow = band;
      _levelBandSince = now;
    }
    // Mode grands boutons, avant la lecture : la voix dit « Droit » ou « Penché
    // à gauche, 4 degrés » quand l'état reste le même 1,2 s (pas pendant la
    // lecture, pour ne pas couvrir les sous-titres).
    if (s.largeMode &&
        !_reading &&
        band != 1 &&
        band != _levelSpokenBand &&
        now.difference(_levelBandSince) > const Duration(milliseconds: 1200) &&
        (_levelSpokenAt == null || now.difference(_levelSpokenAt!) > const Duration(milliseconds: 2500))) {
      _levelSpokenBand = band;
      _levelSpokenAt = now;
      _announce(levelText(roll));
    }
  }

  /// Curseur de luminosité : réglage à la main ; remis au milieu (0), la
  /// caméra repasse en exposition automatique.
  void _onExposureSlider(double v) {
    _exposureManual = v.abs() >= 0.05;
    _exposureGuide.reset();
    _setExposure(_exposureManual ? v : 0);
  }

  /// Zone des sous-titres dans l'image « à l'endroit » (fractions).
  Rect get _cameraZone {
    final crop = _crop;
    return Rect.fromLTRB(
      crop.ox + s.roiLeft * crop.vw,
      crop.oy + _roiTop * crop.vh,
      crop.ox + s.roiRight * crop.vw,
      crop.oy + _roiBottom * crop.vh,
    );
  }

  /// Réglages de la caméra pour bien voir les sous-titres (03/12/2026,
  /// « améliore la détection du texte ») :
  /// - lumière mesurée et mise au point sur la zone jaune, plutôt que sur
  ///   toute la pièce (la télé était souvent brûlée, ou floue) ;
  /// - exposition automatique ([ExposureGuide]) si la zone reste trop claire.
  void _adjustCamera(CameraImage image, CameraDescription cam) {
    final c = _controller;
    if (c == null || !c.value.isInitialized || s.screenSource) return;
    final zone = _cameraZone;
    final now = DateTime.now();
    final point = Offset(zone.center.dx.clamp(0.0, 1.0), zone.center.dy.clamp(0.0, 1.0));
    final moved = _meterPoint == null || (_meterPoint! - point).distance > 0.04;
    if (moved && (_meterAt == null || now.difference(_meterAt!) > const Duration(seconds: 1))) {
      _meterPoint = point;
      _meterAt = now;
      if (c.value.exposurePointSupported) c.setExposurePoint(point).catchError((_) {});
      if (c.value.focusPointSupported) c.setFocusPoint(point).catchError((_) {});
    }
    if (_exposureManual || _maxExposure <= _minExposure) return;
    final light = zoneLight(image, cam, _orientation, zone);
    if (light == null) return;
    final next = _exposureGuide.next(
      mean: light.mean,
      clipped: light.clipped,
      current: _exposure,
      min: _minExposure,
      max: _maxExposure,
    );
    if (next != null) _setExposure(next);
  }

  Future<void> _openSettings() async {
    final wasPhoto = s.photoMode;
    // De nouvelles voix ont pu être installées depuis le dernier passage.
    _catalog.load(await _speech.rawVoices());
    if (!mounted) return;
    _flushLearn();
    _saveAiStats(); // « Évolution de l'IA » : film en cours à jour
    _aiStats.status = _aiStatus();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SettingsSheet(
        settings: s,
        voice: _voice,
        voiceMissing: _voiceMissing,
        catalog: _catalog,
        translator: _translator,
        primaryVoice: _primaryVoice,
        onVoiceChanged: _applyVoice,
        onEngineChanged: (engine) async {
          s.ttsEngine = engine;
          await _speech.setEngine(engine);
          await _applyVoice();
          _catalog.load(await _speech.rawVoices());
        },
        onInstallVoices: () => SystemBridge.installVoices(s.ttsEngine),
        onPreviewVoice: (lang, voice, pitch) => _speech.say(
          languageFor(lang).sample,
          locale: languageFor(lang).ttsLocale,
          voice: voice,
          pitch: pitch,
        ),
        onResetZone: () => setState(s.resetZones),
        learner: _learner,
        wordSync: _wordSync,
        misread: _misread,
        aiStats: _aiStats,
        onSpeak: (text) => _speech.say(text, locale: 'fr-FR', voice: _primaryVoice('fr')),
        onLearnedChanged: _saveLearned,
        update: _update,
        onCheckUpdate: _manualCheckUpdate,
        onUpdate: (info) {
          // Réglages fermés : la progression et la demande d'Android s'affichent.
          Navigator.of(context).pop();
          _runUpdate(info);
        },
        onTutorial: () {
          Navigator.of(context).pop();
          _openTutorial();
        },
      ),
    );
    _speech.interrupt = s.interrupt;
    _speech.autoRate = s.autoRate;
    _learner.enabled = s.learnWords; // « Apprendre les mots des films » changé
    _applyMute(); // « Voix seulement dans les écouteurs » changé
    _applyScript(); // écriture des sous-titres changée dans les réglages
    _scheduleDim(); // écran noir activé ou désactivé dans les réglages
    _tracker.stableFrames = s.stableFrames;
    _tracker.fastClean = s.reactivity < 2;
    _translator
      ..deeplKey = s.effectiveDeeplKey
      ..azureKey = s.effectiveAzureKey
      ..azureRegion = s.effectiveAzureRegion;
    if (s.photoMode != wasPhoto) await _applyAnalysisMode();
    // Caméra haute définition activée ou coupée : la caméra est rouverte.
    if (Platform.isAndroid && !s.screenSource && s.hdCamera != _hdCameraOn) {
      if (_reading) await _stopReadingAsync();
      await _releaseCamera();
      await _initCamera();
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _accelSub?.cancel();
    _roll.dispose();
    _closed = true;
    WidgetsBinding.instance.removeObserver(this);
    Premium.instance.removeListener(_onPremium);
    _releaseCamera();
    _recognizer.close();
    _langDetector.close();
    _translator.close();
    _screen.dispose();
    _dimTimer?.cancel();
    _locTimer?.cancel();
    _heldTimer?.cancel();
    _flushLearn();
    if (_learnSaveTimer != null) _saveLearned();
    // Mode écran : la capture peut continuer sans l'application ; le film est
    // enregistré et sera repris à la réouverture.
    if (s.screenSource && _reading) {
      _aiTimer?.cancel();
      _saveAiStats();
    } else {
      _endAiSession();
    }
    _speech.boost.removeListener(_onBoost);
    if (_dimmed) {
      SystemBridge.setBrightness(-1);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    _speech.stop();
    WakelockPlus.disable();
    super.dispose();
  }

  // ------------------------------------------------------------- interface

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final landscapeUi = MediaQuery.orientationOf(context) == Orientation.landscape;
    _uiLandscape = landscapeUi;
    if (_dimmed) return _buildDimmed();
    final banner = _voiceMissing
        ? MaterialBanner(
            content: Text(
              'La voix « ${_voice.label} » n\'est pas installée sur ce téléphone. '
              'Installez-la dans les réglages de synthèse vocale du téléphone.',
            ),
            actions: const [SizedBox.shrink()],
          )
        : null;

    // Tout toucher repousse l'écran noir.
    return Listener(
      onPointerDown: (_) => _scheduleDim(),
      child: Scaffold(
      appBar: AppBar(
        toolbarHeight: landscapeUi ? 44 : null,
        leading: Updater.supported ? _buildUpdateButton() : null,
        title: Row(mainAxisSize: MainAxisSize.min, children: [
          LogoMark(size: landscapeUi ? 26 : 30),
          const SizedBox(width: 10),
          Wordmark(fontSize: landscapeUi ? 19 : 22),
        ]),
        actions: [
          IconButton(
            tooltip: Premium.instance.has(PlusFeature.history)
                ? 'Historique des sous-titres'
                : 'Historique des sous-titres (VoxLiso Plus)',
            icon: const Icon(Icons.history),
            onPressed: _openHistory,
          ),
          if (!s.screenSource)
            IconButton(
              tooltip: 'Tester sur une photo',
              icon: const Icon(Icons.document_scanner_outlined),
              onPressed: _controller == null ? null : _testPhoto,
            ),
          IconButton(
            tooltip: 'Réglages',
            icon: const Icon(Icons.tune),
            onPressed: _openSettings,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: landscapeUi
            // Paysage : aperçu à gauche, commandes à droite.
            ? Row(children: [
                Expanded(
                  child: Column(children: [
                    Expanded(child: Center(child: _buildPreview())),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                      child: _buildDiagPanel(capped: true),
                    ),
                  ]),
                ),
                SizedBox(
                  width: 330,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(12, 8, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (banner != null) banner,
                        ..._buildControls(theme),
                      ],
                    ),
                  ),
                ),
              ])
            // Portrait : aperçu en haut, commandes en bas.
            // L'aperçu prend la hauteur de l'image (au plus 60 % de l'écran),
            // sans bandes vides : il reste plus de place pour les commandes.
            // Le diagnostic est en tête des commandes et défile avec elles
            // (avant, fixe, il semblait recouvrir le dernier texte lu).
            : LayoutBuilder(
                builder: (context, box) => Column(children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: box.maxHeight * 0.6),
                    child: Center(heightFactor: 1, child: _buildPreview()),
                  ),
                  if (banner != null) banner,
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildDiagPanel(),
                          const SizedBox(height: 8),
                          ..._buildControls(theme),
                        ],
                      ),
                    ),
                  ),
                ]),
              ),
          ),
        ]),
      ),
      ),
    );
  }

  List<Widget> _buildControls(ThemeData theme) {
    final large = s.largeMode;
    final a11y = large || MediaQuery.accessibleNavigationOf(context);
    final controls = <Widget>[
      _buildLastText(theme),
      if (large && _history.last != null) ...[
        const SizedBox(height: 8),
        SizedBox(
          height: 64,
          child: FilledButton.tonalIcon(
            onPressed: () => _replay(_history.last!),
            icon: const Icon(Icons.replay, size: 30),
            label: const Text('Répéter la dernière phrase', style: TextStyle(fontSize: 20)),
          ),
        ),
      ],
      if (ScreenCapture.isAvailable) ...[
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(
              value: 'camera',
              icon: Icon(Icons.videocam_outlined),
              label: Text('Caméra'),
              tooltip: 'Sous-titres de la télé ou de l\'ordinateur',
            ),
            ButtonSegment(
              value: 'screen',
              icon: Icon(Icons.smartphone),
              label: Text('Écran du téléphone'),
              tooltip: 'Vidéos regardées sur ce téléphone (YouTube, navigateur…)',
            ),
          ],
          selected: {s.source},
          showSelectedIcon: false,
          onSelectionChanged: (v) => _setSource(v.first),
        ),
      ],
      const SizedBox(height: 8),
      _buildLocateButton(),
      if (!s.screenSource && _controller != null) ...[
        const SizedBox(height: 8),
        _buildProfiles(),
      ],
      if (!s.screenSource && _maxZoom > _minZoom) _buildZoom(),
      if (!s.screenSource && _maxExposure > _minExposure) _buildExposure(),
      if (a11y) ...[
        const SizedBox(height: 8),
        _buildZoneButtons(large),
      ],
      const SizedBox(height: 8),
      // Langue : « Auto » (reconnue sur chaque sous-titre) ou celle du téléphone.
      Builder(builder: (context) {
        final phone = _phoneLang;
        return FittedBox(
          fit: BoxFit.scaleDown,
          child: SegmentedButton<String>(
            segments: [
              const ButtonSegment(
                value: 'auto',
                label: Text('Auto'),
                tooltip: 'Détection automatique de la langue',
              ),
              ButtonSegment(
                value: phone.code,
                label: Text(phone.label),
                tooltip: 'Langue du téléphone : tout est lu en ${phone.label.toLowerCase()}',
              ),
            ],
            selected: {s.lang == phone.code ? phone.code : 'auto'},
            showSelectedIcon: false,
            style: ButtonStyle(
              visualDensity: large ? VisualDensity.standard : VisualDensity.compact,
              minimumSize: large ? const WidgetStatePropertyAll(Size(0, 56)) : null,
            ),
            onSelectionChanged: (v) => _setLanguage(v.first),
          ),
        );
      }),
      const SizedBox(height: 12),
      SizedBox(
        height: large ? 104 : 64,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: _reading ? Colors.red.shade700 : null,
            textStyle: TextStyle(fontSize: large ? 28 : 20, fontWeight: FontWeight.bold),
          ),
          onPressed: s.screenSource || _controller != null ? _toggleReading : null,
          icon: Icon(_reading ? Icons.stop : Icons.record_voice_over, size: large ? 40 : 28),
          label: Text(_reading ? 'Arrêter la lecture' : 'Lire les sous-titres'),
        ),
      ),
      // Pause / reprise (aussi dans la notification).
      if (_reading) ...[
        const SizedBox(height: 8),
        SizedBox(
          height: large ? 64 : 48,
          child: OutlinedButton.icon(
            onPressed: _paused ? _resume : _pause,
            icon: Icon(_paused ? Icons.play_arrow : Icons.pause, size: large ? 32 : 24),
            label: Text(_paused ? 'Reprendre' : 'Pause'),
          ),
        ),
        // « Mal lu » : signale le dernier sous-titre dit (aussi dans la notification).
        const SizedBox(height: 8),
        SizedBox(
          height: large ? 64 : 48,
          child: Semantics(
            hint: 'Signale que la dernière phrase lue était fausse',
            child: OutlinedButton.icon(
              onPressed: _reportMisread,
              icon: Icon(Icons.flag_outlined, size: large ? 32 : 24),
              label: const Text('Mal lu'),
            ),
          ),
        ),
      ],
      if (s.headphonesOnly && !_headphones) ...[
        const SizedBox(height: 8),
        Text(
          'Voix coupée : aucun écouteur connecté (réglage « Voix seulement dans les écouteurs »).',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
        ),
      ],
    ];
    if (!large) return controls;
    // Mode grands boutons : textes agrandis dans le panneau de commandes.
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return [
      MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(math.max(scale, 1.3))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: controls),
      ),
    ];
  }

  Widget _buildZoneButtons(bool large) {
    final (top, bottom) = _zone;
    Widget b(String label, IconData icon, VoidCallback onTap) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: SizedBox(
              height: large ? 64 : 48,
              child: OutlinedButton(
                onPressed: onTap,
                style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                child: Semantics(
                  label: label,
                  excludeSemantics: true,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(icon),
                    Text(label, style: const TextStyle(fontSize: 12), maxLines: 1),
                  ]),
                ),
              ),
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
        'Zone des sous-titres : de ${(top * 100).round()} à ${(bottom * 100).round()} %'
        '${s.screenSource ? (_screenEditLandscape ? ' (paysage)' : ' (portrait)') : ''}',
      ),
      const SizedBox(height: 4),
      Row(children: [
        b('Monter', Icons.arrow_upward, () => _nudgeZone(move: -0.04)),
        b('Descendre', Icons.arrow_downward, () => _nudgeZone(move: 0.04)),
        b('Agrandir', Icons.unfold_more, () => _nudgeZone(grow: 0.06)),
        b('Réduire', Icons.unfold_less, () => _nudgeZone(grow: -0.06)),
      ]),
      if (!s.screenSource) ...[
        const SizedBox(height: 6),
        Row(children: [
          b('Plus étroite', Icons.width_normal, () => _widenZone(-0.1)),
          b('Plus large', Icons.width_wide, () => _widenZone(0.1)),
        ]),
      ],
    ]);
  }

  Widget _buildPreview() {
    if (s.screenSource) return _buildScreenPanel();
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.videocam_off, size: 56),
          const SizedBox(height: 12),
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: () {
              setState(() => _error = null);
              _initCamera();
            },
            child: const Text('Réessayer'),
          ),
        ]),
      );
    }
    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      return const CircularProgressIndicator();
    }
    // Reconstruit l'aperçu à chaque changement d'orientation de la caméra,
    // pour que la bande jaune reste alignée sur l'image.
    return ValueListenableBuilder<CameraValue>(
      valueListenable: c,
      builder: (context, value, _) => _buildPreviewContent(c),
    );
  }

  Widget _buildPreviewContent(CameraController c) {
    final o = _orientation;
    final land = isLandscape(o);
    final ar = c.value.aspectRatio;
    // Sur Android, l'image du module caméra doit être tournée selon l'orientation
    // (comme le fait CameraPreview) ; sur iPhone elle l'est déjà.
    final turns = Platform.isAndroid
        ? const {
              DeviceOrientation.portraitUp: 0,
              DeviceOrientation.landscapeRight: 1,
              DeviceOrientation.portraitDown: 2,
              DeviceOrientation.landscapeLeft: 3,
            }[o] ??
            0
        : 0;
    final imageAspect = land ? ar : 1 / ar;
    return AspectRatio(
      aspectRatio: _wide ? 16 / 9 : 9 / 16,
      child: Stack(fit: StackFit.expand, children: [
        ClipRect(
          child: FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(
              width: 1000 * imageAspect,
              height: 1000,
              child: RotatedBox(quarterTurns: turns, child: c.buildPreview()),
            ),
          ),
        ),
        RoiOverlay(
          top: _roiTop,
          bottom: _roiBottom,
          left: s.roiLeft,
          right: s.roiRight,
          boxes: _boxes,
          mirror: _cameraMirror,
          onChanged: (t, b) => setState(() => _setRoi(t, b)),
          onHorizontalChanged: (l, r) => setState(() {
            s.roiLeft = l;
            s.roiRight = r;
          }),
          onChangeEnd: () {},
        ),
        if (s.levelBubble)
          Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: IgnorePointer(
                child: ValueListenableBuilder<double?>(
                  valueListenable: _roll,
                  builder: (_, roll, _) => LevelBubble(roll: roll),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  /// Diagnostic, dans un cadre sous l'image (demandes du 25/11/2026 : plus de
  /// bouton, toutes les valeurs sous l'écran, fond de la couleur de
  /// l'application et non noir). Texte entier ; [capped] (paysage, colonne
  /// fixe) : 120 points de haut au plus, puis il défile. Ignoré par TalkBack et
  /// VoiceOver, qui le reliraient à chaque image analysée.
  /// Taille des sous-titres dans l'image, et s'il faut zoomer (seule
  /// information gardée sous l'image depuis le 14/12/2026 : « enlève l'analyse
  /// de l'écran, version, vitesse de l'image… garde juste la grosseur des
  /// sous-titres, pour savoir s'il faut zoomer »).
  String get _sizeStatus {
    if (_lineHeights.length < 3) {
      return 'Taille des sous-titres : visez des sous-titres pour la mesurer.';
    }
    final h = [..._lineHeights]..sort();
    final px = h[h.length ~/ 2].round();
    if (px < 18) return 'Sous-titres trop petits ($px px) : zoomez ou rapprochez le téléphone.';
    if (px < 24) return 'Sous-titres un peu petits ($px px) : zoomer un peu aiderait.';
    if (px > 90) return 'Sous-titres très gros ($px px) : dézoomez si des mots sont coupés.';
    return 'Taille des sous-titres : bonne ($px px), pas besoin de zoomer.';
  }

  Widget _buildDiagPanel({bool capped = false}) {
    final scheme = Theme.of(context).colorScheme;
    // Écran du téléphone : pas de zoom possible, rien à dire (sauf diagnostic
    // détaillé demandé dans les réglages).
    if (s.screenSource && !s.detailedDiag) return const SizedBox.shrink();
    final size = s.screenSource ? null : _sizeStatus;
    final text = Text(
      s.detailedDiag ? (size == null ? _diag : '$size\n$_diag') : size!,
      style: TextStyle(
        color: scheme.onSurface.withValues(alpha: s.detailedDiag ? 0.75 : 0.9),
        fontSize: s.detailedDiag ? 11 : 13,
        height: 1.3,
      ),
    );
    // La taille est lue par TalkBack ; le diagnostic détaillé, qui change à
    // chaque image, ne l'est pas.
    return Semantics(
      label: size,
      excludeSemantics: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        constraints: capped ? const BoxConstraints(maxHeight: 120) : null,
        decoration: BoxDecoration(
          color: scheme.surface,
          border: Border.all(color: scheme.outlineVariant),
          borderRadius: BorderRadius.circular(8),
        ),
        child: capped ? SingleChildScrollView(child: text) : text,
      ),
    );
  }

  /// Mode « Écran du téléphone » : schéma du téléphone avec la bande à régler.
  Widget _buildScreenPanel() {
    final theme = Theme.of(context);
    final land = _screenEditLandscape;
    final (top, bottom) = _screenBand(land);
    final boxes = _screenBoxesLandscape == land ? _screenBoxes : const <DetectedBox>[];
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, icon: Icon(Icons.stay_current_portrait), label: Text('Portrait')),
            ButtonSegment(value: true, icon: Icon(Icons.stay_current_landscape), label: Text('Plein écran')),
          ],
          selected: {land},
          showSelectedIcon: false,
          onSelectionChanged: (v) => setState(() => _screenEditLandscape = v.first),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: land ? 19.5 / 9 : 9 / 19.5,
              child: Container(
                decoration: BoxDecoration(
                  color: kBrandNavy,
                  border: Border.all(color: theme.colorScheme.outline, width: 3),
                  borderRadius: BorderRadius.circular(18),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(fit: StackFit.expand, children: [
                  // Emplacement typique de la vidéo.
                  if (!land)
                    const Align(
                      alignment: Alignment(0, -0.62),
                      child: FractionallySizedBox(
                        heightFactor: 0.28,
                        widthFactor: 1,
                        child: ColoredBox(color: Color(0xFF2A3A6B)),
                      ),
                    )
                  else
                    const ColoredBox(color: Color(0xFF2A3A6B)),
                  RoiOverlay(
                    top: top,
                    bottom: bottom,
                    boxes: boxes,
                    mirror: _screenMirror(land),
                    onChanged: (t, b) => setState(() {
                      if (land) {
                        s.screenTopLandscape = t;
                        s.screenBottomLandscape = b;
                      } else {
                        s.screenTop = t;
                        s.screenBottom = b;
                      }
                    }),
                    onChangeEnd: () {},
                  ),
                ]),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _reading
              ? 'Lecture en cours : ouvrez votre vidéo avec les sous-titres activés.'
              : 'Placez la bande là où les sous-titres apparaissent sur votre écran '
                  '(portrait et plein écran se règlent séparément), puis appuyez sur « Lire ».',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
        Text(
          'Fonctionne avec YouTube, le navigateur, vos vidéos… '
          'Pas avec Netflix, Disney+ ni Prime Video (écran protégé).',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
        ),
      ]),
    );
  }

  Widget _buildLastText(ThemeData theme) {
    final hint = _textOutsideOnly
        ? 'Du texte est vu en dehors de la bande jaune (cadres orange) : '
            'faites glisser la bande dessus.'
        : _reading
        ? 'En attente d\'un sous-titre…'
        : s.screenSource
        ? 'Appuyez sur « Lire », autorisez la capture, puis ouvrez votre vidéo.'
        : 'Visez l\'écran, placez la bande jaune sur les sous-titres, puis appuyez sur « Lire ».';
    final boost = _speech.boost.value;
    return Container(
      constraints: const BoxConstraints(minHeight: 72),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (s.autoLang || (kTranslationEnabled && _translateTo.isNotEmpty) || boost > 1.0)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                [
                  if (s.autoLang) 'Langue détectée : ${languageName(_langDetector.current)}',
                  if (kTranslationEnabled && _translateTo.isNotEmpty)
                    'lu en ${languageFor(_translateTo).label}'
                        '${_lastOriginal.isNotEmpty && _translationEngine.isNotEmpty ? ' ($_translationEngine)' : ''}',
                  if (boost > 1.0) 'voix accélérée ×${boost.toStringAsFixed(2).replaceAll('.', ',')}',
                ].join(' · '),
                style: theme.textTheme.labelMedium
                    ?.copyWith(color: theme.colorScheme.primary),
              ),
            ),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Text(
                _lastSpoken.isEmpty ? hint : _lastSpoken,
                maxLines: s.largeMode ? 4 : 3,
                overflow: TextOverflow.ellipsis,
                style: _lastSpoken.isEmpty
                    ? theme.textTheme.bodyMedium
                    : (s.largeMode ? theme.textTheme.headlineSmall : theme.textTheme.titleMedium)
                        ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            if (!s.largeMode && _history.last != null)
              IconButton(
                tooltip: 'Répéter la dernière phrase',
                icon: const Icon(Icons.replay),
                onPressed: () => _replay(_history.last!),
              ),
          ]),
          if (_lastOriginal.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Original : $_lastOriginal',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ),
          if (_translateWarning != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _translateWarning!,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }

  /// Zoom : bouton « − », barre de réglage, valeur et bouton « + »
  /// (21/12/2026 : « dans le zoom, mets un bouton plus, moins et la barre de
  /// réglage »). Les boutons avancent d'un demi-zoom, se désactivent aux
  /// bouts, et la valeur est annoncée (lecteur d'écran, et voix en mode grands
  /// boutons).
  Widget _buildZoom() {
    final z = _zoom.clamp(_minZoom, _maxZoom).toDouble();
    final size = s.largeMode ? 36.0 : 26.0;
    void step(int dir) {
      final next = nextZoom(z, _minZoom, _maxZoom, dir);
      if ((next - z).abs() < 1e-6) return;
      HapticFeedback.selectionClick();
      _setZoom(next);
      s.zoom = next;
      // Pas pendant la lecture : la voix lit les sous-titres.
      if (!_reading) _announce('Zoom ${zoomLabel(next).substring(1)}');
    }

    return Row(children: [
      IconButton.filledTonal(
        tooltip: 'Dézoomer',
        iconSize: size,
        icon: const Icon(Icons.remove),
        onPressed: z > _minZoom + 1e-6 ? () => step(-1) : null,
      ),
      Expanded(
        child: Semantics(
          label: 'Zoom',
          child: Slider(
            value: z,
            min: _minZoom,
            max: _maxZoom,
            label: zoomLabel(_zoom),
            divisions: ((_maxZoom - _minZoom) * 4).round().clamp(1, 100),
            onChanged: _setZoom,
            onChangeEnd: (v) => s.zoom = v,
          ),
        ),
      ),
      Semantics(
        liveRegion: true,
        label: 'Zoom ${zoomLabel(z).substring(1)}',
        excludeSemantics: true,
        child: SizedBox(
          width: s.largeMode ? 64 : 48,
          child: Text(
            zoomLabel(z),
            textAlign: TextAlign.center,
            style: s.largeMode ? Theme.of(context).textTheme.titleMedium : null,
          ),
        ),
      ),
      IconButton.filledTonal(
        tooltip: 'Zoomer',
        iconSize: size,
        icon: const Icon(Icons.add),
        onPressed: z < _maxZoom - 1e-6 ? () => step(1) : null,
      ),
    ]);
  }

  Widget _buildExposure() {
    return Row(children: [
      const Icon(Icons.brightness_low),
      Expanded(
        child: Semantics(
          label: 'Luminosité de la caméra',
          child: Slider(
            value: _exposure.clamp(_minExposure, _maxExposure).toDouble(),
            min: _minExposure,
            max: _maxExposure,
            label: _exposureManual ? _exposure.toStringAsFixed(1) : 'auto',
            onChanged: _onExposureSlider,
          ),
        ),
      ),
      const Icon(Icons.brightness_high),
    ]);
  }
}

/// Image où un sous-titre a été lu (mode caméra), pour « Mal lu ».
typedef _Shot = ({CameraImage image, CameraDescription camera, DeviceOrientation orientation, Rect zone});

/// Dernier sous-titre dit, gardé pour un éventuel « Mal lu ».
class _SaidRecord {
  _SaidRecord({
    required this.time,
    required this.lang,
    required this.said,
    required this.read,
    required this.readings,
    required this.changes,
    required this.applied,
    this.shot,
  });
  final DateTime time;
  final String lang;
  final String said;
  final String read;
  final List<String> readings;
  final List<String> changes;
  final List<(String, String)> applied;
  final _Shot? shot;
}
