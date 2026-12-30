#!/usr/bin/env bash
# Vérifications de sécurité du lot 6 et de la question 8. À lancer sur manager1.
# Le mot de passe n'est jamais affiché : on vérifie seulement s'il apparaît.
set -uo pipefail
cd "$(dirname "$0")/.."
mkdir -p preuves
APP=$(docker ps -q -f name=monapp_app | head -n 1)
if [ -z "$APP" ]; then
  echo "Aucun conteneur app sur ce nœud. Lancez : docker service update --force monapp_app" >&2; exit 1
fi
SECRET=$(docker exec "$APP" cat /run/secrets/redis_password)
[ -n "$SECRET" ] || { echo "Secret illisible" >&2; exit 1; }

# chercher <texte> <commande...> : dit si la commande révèle le texte
chercher() {
  local texte="$1"; shift
  if "$@" 2>/dev/null | grep -cF -- "$texte" >/dev/null; then echo "RÉVÉLÉ      : $*"; else echo "non révélé  : $*"; fi
}
verifier() {
  echo "### Secret Swarm"
  docker secret ls
  echo; echo "### Réseau backnet : option encrypted"
  docker network inspect monapp_backnet --format '{{.Name}} {{.Driver}} {{json .Options}}'
  echo; echo "### Utilisateur du conteneur app (ne doit pas être root)"
  docker exec "$APP" id
  echo; echo "### Le secret est un fichier en lecture seule, monté en mémoire"
  docker exec "$APP" ls -l /run/secrets/redis_password
  docker exec "$APP" grep /run/secrets/redis_password /proc/mounts
  echo; echo "### Variables d'environnement de app (aucun mot de passe)"
  docker exec "$APP" env | grep REDIS

  echo; echo "### Question 8 : une variable d'environnement (conteneur de démonstration)"
  docker rm -f demo-env >/dev/null 2>&1
  docker run -d --rm --name demo-env -e DEMO_PASSWORD=valeur-de-demo \
    "$(docker inspect "$APP" --format '{{.Config.Image}}')" sleep 60 >/dev/null
  chercher valeur-de-demo docker inspect demo-env
  chercher valeur-de-demo docker exec demo-env env
  docker rm -f demo-env >/dev/null
  echo; echo "### Question 8 : le secret redis_password, avec les mêmes commandes"
  chercher "$SECRET" docker inspect "$APP"
  chercher "$SECRET" docker exec "$APP" env
  chercher "$SECRET" docker secret inspect redis_password
  chercher "$SECRET" docker service inspect monapp_app
  echo; echo "### Mot de passe absent des fichiers du projet"
  if grep -rqF -- "$SECRET" . ; then echo "TROUVÉ : à corriger !"; else echo "Absent du dossier du projet"; fi
}
verifier 2>&1 | tee preuves/lot6-securite.txt
