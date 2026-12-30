#!/usr/bin/env bash
# Construit une version de monapp et l'envoie dans le registry du cluster.
# À lancer sur manager1 : ./build-push.sh 2.0   (ou 2.1, ou 2.2)
set -euo pipefail

VERSION="${1:-2.0}"
# Registry du cluster par défaut ; la GitHub Action utilise ghcr.io
IMAGE="${IMAGE_BASE:-127.0.0.1:5000/monapp}:$VERSION"
DOSSIER_APP="$(cd "$(dirname "$0")/../app" && pwd)"

case "$VERSION" in
  2.0) MESSAGE="Bonjour";          CODE=200 ;;
  2.1) MESSAGE="Bonjour, nouvelle version"; CODE=200 ;;
  2.2) MESSAGE="Version defaillante"; CODE=500 ;;  # /health renvoie 500, exprès
  *)   echo "Version inconnue : $VERSION (2.0, 2.1 ou 2.2)" >&2; exit 1 ;;
esac

docker build -t "$IMAGE" \
  --build-arg APP_VERSION="$VERSION" \
  --build-arg APP_MESSAGE="$MESSAGE" \
  --build-arg HEALTH_CODE="$CODE" \
  "$DOSSIER_APP"
docker push "$IMAGE"
