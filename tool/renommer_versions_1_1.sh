#!/usr/bin/env bash
# Renomme les versions publiées depuis l'intégration de l'IA (apprentissage des
# mots, v1.0.99 du 28/11/2026) en 1.1.000, 1.1.001… dans « Releases ».
# Lancé une seule fois par la compilation (tâche « version » de
# .github/workflows/build.yml, sur main), avant le calcul du numéro : la
# compilation comptera ces 12 versions et publiera la 1.1.012.
#
# Seuls le nom de la version et son étiquette (tag) changent. L'APK de chaque
# version garde le numéro avec lequel il a été compilé (1.0.x) : c'est ce
# numéro que l'application affiche une fois installée.
set -euo pipefail
REPO="${REPO:-sairus95/VoxLiso}"

# ancienne -> nouvelle
MAP="
1.0.99  1.1.000
1.0.101 1.1.001
1.0.104 1.1.002
1.0.107 1.1.003
1.0.109 1.1.004
1.0.111 1.1.005
1.0.114 1.1.006
1.0.116 1.1.007
1.0.118 1.1.008
1.0.121 1.1.009
1.0.123 1.1.010
1.0.127 1.1.011
"

echo "$MAP" | while read -r old new; do
  [ -z "$old" ] && continue
  # Déjà renommée ? (la release v$old n'existe plus)
  if ! id=$(gh api "repos/$REPO/releases/tags/v$old" --jq .id 2>/dev/null); then
    echo "v$old : déjà fait"
    continue
  fi
  sha=$(gh api "repos/$REPO/commits/v$old" --jq .sha)
  # Étiquette créée par GitHub en même temps que la release est déplacée
  # (créer l'étiquette à part est refusé au jeton de la compilation quand la
  # version avait modifié les fichiers de .github/workflows).
  # 1) créer l'étiquette (refusé au jeton de la compilation pour certaines
  #    versions), 2) y déplacer la release.
  gh api "repos/$REPO/git/ref/tags/v$new" > /dev/null 2>&1 \
    || gh api -X POST "repos/$REPO/git/refs" -f ref="refs/tags/v$new" -f sha="$sha" > /dev/null \
    || true
  if ! gh api -X PATCH "repos/$REPO/releases/$id" -f tag_name="v$new" \
    -f target_commitish="$sha" -f name="VoxLiso $new" > /dev/null; then
    echo "::warning::v$old pas renommée (à faire à la main sur la page Releases)"
    continue
  fi
  gh api -X DELETE "repos/$REPO/git/refs/tags/v$old" \
    || echo "::warning::étiquette v$old pas supprimée (à effacer à la main)"
  echo "v$old -> v$new"
done
# La plus récente reste « Latest ».
if id=$(gh api "repos/$REPO/releases/tags/v1.1.011" --jq .id 2>/dev/null); then
  gh api -X PATCH "repos/$REPO/releases/$id" -f make_latest=true > /dev/null || true
fi
echo "Terminé."
