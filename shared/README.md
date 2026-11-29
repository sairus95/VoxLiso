# Mots partagés

- `mots-communs.json` : la **liste commune**, au format `voxliso-words` (voir
  `lib/word_pack.dart`). Seulement les mots appris sur au moins 3 téléphones
  différents. Les applications la téléchargent une fois par jour (Réglages >
  « Recevoir les mots des autres utilisateurs ») ; les mots arrivent « à
  confirmer ». Mise à jour chaque nuit par la tâche « Liste commune des mots »
  (`.github/workflows/shared-words.yml`), qui propose les changements à valider.
- `config.json` : adresse du relais où les téléphones qui l'acceptent envoient
  leurs mots (`relay`), et `upload` pour suspendre tous les envois sans mettre
  l'application à jour. Écrit par la tâche « Relais des mots » (`relay.yml`).

Les listes de chaque téléphone ne sont jamais publiées ici : seulement leur fusion.
