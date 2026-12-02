/// Qui parle ? Voix de chaque réplique pour « Une voix par personnage ».
///
/// Retour du 02/12/2026 : « quand deux personnes se parlent, on entend une
/// seule voix ». Avant, chaque sous-titre recommençait par la voix principale
/// et seuls les dialogues à tirets d'un même sous-titre changeaient de voix ;
/// or la plupart des échanges sont des sous-titres séparés (« Tu viens ? »,
/// puis « Non. »).
///
/// Le texte seul ne dit pas qui parle ; on suit les indices des sous-titres :
/// - un sous-titre qui commence par un tiret ouvre une nouvelle réplique :
///   l'autre personne ;
/// - une phrase qui continue (pas de point final, « … », minuscule au début
///   du suivant) : la même personne ;
/// - une question suivie d'une nouvelle phrase : la réponse, l'autre personne ;
/// - sinon, la même personne continue ;
/// - dans un même sous-titre, chaque tiret change de personne ;
/// - après 8 s sans sous-titre (nouvelle scène), on repart de la voix principale.
class DialogueTurns {
  DialogueTurns({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  /// Silence après lequel la conversation recommence (nouvelle scène).
  static const Duration newScene = Duration(seconds: 8);

  static final RegExp _sentenceEnd = RegExp(r'''[.!?…。！？]["»”’)\]]*$''');
  static final RegExp _questionEnd = RegExp(r'''[?？]["»”’)\]]*$''');
  static final RegExp _letter = RegExp(r'\p{L}', unicode: true);

  /// Voix de la dernière réplique dite : 0 = principale, 1 = 2e personnage.
  int _last = 0;
  String _lastText = '';
  DateTime? _lastAt;

  void reset() {
    _last = 0;
    _lastText = '';
    _lastAt = null;
  }

  /// Voix (0 ou 1) de chaque réplique d'un sous-titre. [dash] : le
  /// sous-titre commence par un tiret de dialogue.
  List<int> voicesFor(List<String> replies, {bool dash = false}) {
    if (replies.isEmpty) return const [];
    final now = _clock();
    final fresh = _lastAt == null || now.difference(_lastAt!) >= newScene;
    final int first;
    if (fresh) {
      first = 0;
    } else if (dash) {
      first = 1 - _last;
    } else if (continues(_lastText, replies.first)) {
      first = _last;
    } else if (_questionEnd.hasMatch(_lastText.trim())) {
      first = 1 - _last;
    } else {
      first = _last;
    }
    final out = [for (var i = 0; i < replies.length; i++) (first + i) % 2];
    _last = out.last;
    _lastText = replies.last;
    _lastAt = now;
    return out;
  }

  /// [next] continue la phrase de [prev] : pas de point final, phrase
  /// suspendue (« … »), ou [next] commence par une minuscule ou « … ».
  static bool continues(String prev, String next) {
    final p = prev.trim();
    final n = next.trim();
    if (p.isEmpty) return false;
    if (p.endsWith('...') || p.endsWith('…')) return true;
    if (!_sentenceEnd.hasMatch(p)) return true;
    if (n.startsWith('...') || n.startsWith('…')) return true;
    final first = _letter.firstMatch(n)?.group(0);
    return first != null && first != first.toUpperCase() && first == first.toLowerCase();
  }
}
