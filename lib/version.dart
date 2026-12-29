/// Numéro de version, fourni à la compilation par GitHub Actions
/// (`--dart-define=APP_VERSION=1.1.NNN`, même numéro que la page Releases).
const String kAppVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');

/// Clé DeepL intégrée à la compilation (secret GitHub `DEEPL_KEY`, jamais écrite
/// dans le code). Vide si le secret n'existe pas. Ignorée dans la version boutique.
const String kBuiltInDeeplKey = String.fromEnvironment('DEEPL_KEY');

/// Clé et région Microsoft Azure Translator intégrées à la compilation
/// (secrets GitHub `AZURE_TRANSLATOR_KEY` et `AZURE_TRANSLATOR_REGION`).
const String kBuiltInAzureKey = String.fromEnvironment('AZURE_TRANSLATOR_KEY');
const String kBuiltInAzureRegion = String.fromEnvironment('AZURE_TRANSLATOR_REGION');

/// Traduction des sous-titres : de retour le 29/12/2026, en temps réel (« essaie
/// de coller aux sous-titres avec une traduction en temps réel »), après avoir
/// été coupée le 24/11/2026 (« enlève le système de traduction pour l'instant »).
/// `--dart-define=TRANSLATION=false` la coupe de nouveau.
const bool kTranslationEnabled = bool.fromEnvironment('TRANSLATION', defaultValue: true);

/// Créateur de l'application, affiché en bas des Réglages et dans le tutoriel.
const String kAppAuthor = 'Arnauld Dodard';
