#!/usr/bin/env bash
# Renomme les versions publiées depuis l'intégration de l'IA (apprentissage des
# mots, v1.0.99 du 28/11/2026) en 1.1.000, 1.1.001… dans « Releases ».
# À lancer UNE fois, avec `gh` connecté à un compte qui peut écrire dans le
# dépôt, AVANT d'envoyer sur GitHub le passage à la numérotation 1.1.NNN :
# la compilation suivante comptera ces 12 versions et publiera la 1.1.012.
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
  id=$(gh api "repos/$REPO/releases/tags/v$old" --jq .id)
  sha=$(gh api "repos/$REPO/git/ref/tags/v$old" --jq .object.sha)
  # Une étiquette annotée pointe vers un objet « tag » : prendre le commit.
  if [ "$(gh api "repos/$REPO/git/ref/tags/v$old" --jq .object.type)" = "tag" ]; then
    sha=$(gh api "repos/$REPO/git/tags/$sha" --jq .object.sha)
  fi
  gh api -X POST "repos/$REPO/git/refs" -f ref="refs/tags/v$new" -f sha="$sha" > /dev/null
  gh api -X PATCH "repos/$REPO/releases/$id" -f tag_name="v$new" -f name="VoxLiso $new" > /dev/null
  gh api -X DELETE "repos/$REPO/git/refs/tags/v$old"
  echo "v$old -> v$new"
done
# La plus récente reste « Latest ».
gh api -X PATCH "repos/$REPO/releases/$(gh api "repos/$REPO/releases/tags/v1.1.011" --jq .id)" -f make_latest=true > /dev/null
echo "Terminé."
