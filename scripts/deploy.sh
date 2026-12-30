#!/usr/bin/env bash
# Déploie toute l'application en une commande. À lancer sur manager1.
#   ./deploy.sh        (version 2.0)
#   ./deploy.sh 2.1    (autre version)
set -euo pipefail
cd "$(dirname "$0")/.."
export MONAPP_VERSION="${1:-2.0}"

# 1. Image : construite et envoyée seulement si le registry ne l'a pas
if ! curl -sf http://127.0.0.1:5000/v2/monapp/tags/list | grep -q "\"$MONAPP_VERSION\""; then
  bash scripts/build-push.sh "$MONAPP_VERSION"
fi

# 2. Secret : mot de passe aléatoire, jamais affiché ni écrit dans un fichier
if ! docker secret inspect redis_password >/dev/null 2>&1; then
  head -c 32 /dev/urandom | sha256sum | cut -d ' ' -f 1 | tr -d '\n' \
    | docker secret create redis_password - >/dev/null
  echo "Secret redis_password créé"
fi

# 3. Stack : attend que tous les services soient prêts
docker stack deploy --detach=false -c docker-stack.yml monapp

# 4. Outils de supervision (Visualizer, port 8081)
docker stack deploy --detach=true -c docker-stack-outils.yml outils
docker stack services monapp
