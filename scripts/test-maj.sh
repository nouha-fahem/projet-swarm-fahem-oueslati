#!/usr/bin/env bash
# Mises à jour du lot 5, avec mesure de disponibilité. À lancer sur manager1 :
#   ./test-maj.sh 2.1          2.0 -> 2.1 avec start-first
#   ./test-maj.sh 2.2          2.1 -> 2.2 (défaillante) : rollback automatique
#   ./test-maj.sh stop-first   2.0 -> 2.1 avec stop-first (question 7)
# Résultats : preuves/lot5-<test>.txt et preuves/lot5-<test>-mesure.log
set -uo pipefail
TEST="${1:-}"
ORDRE=start-first
case "$TEST" in
  2.1)        DEPART=2.0; CIBLE=2.1 ;;
  2.2)        DEPART=2.1; CIBLE=2.2 ;;
  stop-first) DEPART=2.0; CIBLE=2.1; ORDRE=stop-first ;;
  *) echo "Usage : $0 <2.1|2.2|stop-first>" >&2; exit 1 ;;
esac
cd "$(dirname "$0")/.."
mkdir -p preuves
RAPPORT="preuves/lot5-$TEST.txt"
IMAGE=127.0.0.1:5000/monapp
URL="http://192.168.56.10:8080"
MESURE=""; SUIVI=""; TMP=$(mktemp -d)

version()  { docker service inspect monapp_app --format '{{.Spec.TaskTemplate.ContainerSpec.Image}}' | sed 's/@.*//; s/.*://'; }
en_marche() { docker service ps monapp_app --filter desired-state=running --format '{{.CurrentState}}' | grep -c '^Running'; }
etat()     { docker service inspect monapp_app --format '{{if .UpdateStatus}}{{.UpdateStatus.State}}{{end}}'; }
# Après le dernier remplacement, Swarm surveille encore 20 s (clé monitor) :
# on attend l'état final, completed ou rollback_completed
attendre_fin() {
  sleep 2
  for _ in $(seq 240); do
    case "$(etat)" in updating|rollback_started) sleep 1 ;; *) return 0 ;; esac
  done
  echo "La mise à jour n'est pas finie après 240 s"
}
nettoyer() {
  [ -n "$MESURE" ] && kill "$MESURE" 2>/dev/null
  [ -n "$SUIVI" ] && kill "$SUIVI" 2>/dev/null
  # On remet toujours l'ordre prévu dans docker-stack.yml
  [ "$ORDRE" = stop-first ] && docker service update --quiet --update-order start-first monapp_app >/dev/null
  rm -rf "$TMP"
}
trap nettoyer EXIT
trap 'exit 130' INT

if [ "$(docker node ls --format '{{.Status}} {{.Availability}}' | grep -c '^Ready Active$')" -ne 3 ]; then
  echo "Il faut 3 nœuds Ready/Active." >&2; docker node ls; exit 1
fi

# Préparation (non mesurée) : images dans le registry et bonne version de départ
for v in "$DEPART" "$CIBLE"; do
  curl -sf http://127.0.0.1:5000/v2/monapp/tags/list | grep -c "\"$v\"" >/dev/null || bash scripts/build-push.sh "$v" || exit 1
done
if [ "$(version)" != "$DEPART" ]; then
  echo "Mise en place de la version $DEPART..."
  docker service update --quiet --image "$IMAGE:$DEPART" monapp_app >/dev/null
  attendre_fin
fi
if [ "$ORDRE" = stop-first ]; then
  docker service update --quiet --update-order stop-first monapp_app >/dev/null
  attendre_fin
fi
[ "$(version)" = "$DEPART" ] && [ "$(en_marche)" -eq 3 ] || { echo "app n'est pas prête en version $DEPART" >&2; docker service ps monapp_app; exit 1; }

lancer() {
  echo "### $DEPART -> $CIBLE, order: $ORDRE - $(date '+%d/%m/%Y %H:%M:%S')"
  echo; echo "Avant : $(curl -s --max-time 5 "$URL")"
  bash scripts/mesure.sh "lot5-$TEST-mesure.log" > "$TMP/bilan" & MESURE=$!
  while true; do en_marche >> "$TMP/repliques"; sleep 0.5; done & SUIVI=$!
  sleep 5

  local debut=$SECONDS
  docker service update --quiet --image "$IMAGE:$CIBLE" monapp_app
  attendre_fin
  echo "Durée de l'opération : $((SECONDS - debut)) s"
  sleep 5
  kill "$SUIVI" "$MESURE" 2>/dev/null; wait "$SUIVI" "$MESURE" 2>/dev/null; MESURE=""; SUIVI=""

  echo; echo "État de la mise à jour : $(etat)"
  echo "Détail : $(docker service inspect monapp_app --format '{{if .UpdateStatus}}{{.UpdateStatus.Message}}{{end}}')"
  echo "Version du service : $(version)"
  grep -v 'Mesure en cours' "$TMP/bilan"
  echo "Tâches app en marche, au minimum : $(sort -n "$TMP/repliques" | head -n 1) sur 3"
  echo; echo "### Six appels après l'opération"
  for _ in 1 2 3 4 5 6; do curl -s --max-time 5 "$URL"; done
  echo; echo "### Historique des tâches"
  docker service ps monapp_app --format 'table {{.Name}}\t{{.Image}}\t{{.Node}}\t{{.CurrentState}}\t{{.Error}}'
  echo; echo "Test $TEST terminé. Résultat dans $RAPPORT"
}
lancer > >(tee "$RAPPORT") 2>&1
sleep 0.5
