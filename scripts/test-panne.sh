#!/usr/bin/env bash
# Tests de haute disponibilité du lot 4. À lancer sur manager1 :
#   ./test-panne.sh 1   conteneur app supprimé sur un worker
#   ./test-panne.sh 2   worker2 mis en maintenance (drain)
#   ./test-panne.sh 3   worker2 éteint brutalement
#   ./test-panne.sh 4   worker1 (la base Redis) mis en maintenance
# Résultats : preuves/lot4-testN.txt et preuves/lot4-testN-mesure.log
set -uo pipefail
N="${1:-}"
[[ "$N" =~ ^[1-4]$ ]] || { echo "Usage : $0 <1|2|3|4>" >&2; exit 1; }
cd "$(dirname "$0")/.."
mkdir -p preuves
RAPPORT="preuves/lot4-test$N.txt"
URL="http://192.168.56.10:8080"
MESURE=""
A_REACTIVER=""

ms()       { date +%s%3N; }
duree()    { awk -v a="$1" -v b="$2" 'BEGIN { printf "%.1f s", (b - a) / 1000 }'; }
# Vrai si toutes les tâches voulues tournent (3 app + 2 web + 1 redis).
# On ne se fie pas à la colonne REPLICAS : quand un nœud disparaît, elle compte
# aussi ses anciennes tâches et peut afficher 5/3.
TACHES_VOULUES=6
complet()  { [ "$(docker stack ps monapp --filter desired-state=running \
               --format '{{.CurrentState}}' | grep -c '^Running')" -eq "$TACHES_VOULUES" ]; }
noeuds_ok() { [ "$(docker node ls --format '{{.Status}} {{.Availability}}' | grep -c '^Ready Active$')" -eq 3 ]; }
# attendre <secondes max> <commande> : attend que la commande réussisse
attendre() { local fin=$(( $(ms) + $1 * 1000 )); shift
             until "$@"; do [ "$(ms)" -lt "$fin" ] || return 1; sleep 0.3; done; }
incomplet() { ! complet; }
injoignable() { ! ping -c 1 -W 1 192.168.56.12 >/dev/null 2>&1; }
# Vrai quand Swarm ne veut plus aucune tâche sur worker2
worker2_vide() { ! docker stack ps monapp --filter desired-state=running --format '{{.Node}}' | grep -cx worker2 >/dev/null; }
placement() { docker stack ps monapp --filter desired-state=running \
                --format 'table {{.Name}}\t{{.Node}}\t{{.CurrentState}}'; }

# Quoi qu'il arrive, on arrête la mesure et on réactive le nœud drainé
nettoyer() {
  [ -n "$MESURE" ] && kill "$MESURE" 2>/dev/null
  [ -n "$A_REACTIVER" ] && docker node update --availability active "$A_REACTIVER" >/dev/null
}
trap nettoyer EXIT
trap 'exit 130' INT

if ! noeuds_ok || ! complet; then
  echo "Le cluster n'est pas prêt : il faut 3 nœuds Ready/Active et toutes les répliques." >&2
  docker node ls; docker stack services monapp
  exit 1
fi

# Les tests 1 à 3 visent worker2 : il faut qu'une tâche app y tourne.
# Après un retour de panne, Swarm n'y remet rien tout seul : on répartit.
app_sur_worker2() { docker service ps monapp_app --filter desired-state=running --format '{{.Node}}' | grep -cx worker2 >/dev/null; }
if [ "$N" != 4 ] && ! app_sur_worker2; then
  echo "Aucune tâche app sur worker2 : répartition en cours..."
  docker service update --force --quiet monapp_app >/dev/null
  if ! attendre 60 complet || ! app_sur_worker2; then
    echo "Toujours aucune tâche app sur worker2, test annulé." >&2; exit 1
  fi
fi

lancer() {
  echo "### Test $N - $(date '+%d/%m/%Y %H:%M:%S')"
  echo; echo "### Placement avant"; placement
  echo; echo "Compteur avant : $(curl -s --max-time 5 "$URL")"
  bash scripts/mesure.sh "lot4-test$N-mesure.log" > "/tmp/bilan$N" & MESURE=$!
  sleep 5

  case "$N" in
    1) echo; echo ">>> Dans l'onglet worker2, collez :"
       echo '    docker rm -f $(docker ps -q -f name=monapp_app | head -n 1)'
       attendre 300 incomplet || { echo "Aucune panne détectée"; return 1; }
       T0=$(ms) ;;
    2) echo; echo ">>> worker2 passe en drain"
       A_REACTIVER=worker2; T0=$(ms)
       docker node update --availability drain worker2 >/dev/null
       attendre 60 incomplet || echo "(baisse du nombre de répliques non observée)" ;;
    3) echo; echo ">>> Dans VirtualBox, coupez l'alimentation de VM2 maintenant"
       echo '    (ou dans PowerShell : VBoxManage controlvm VM2 poweroff)'
       attendre 600 injoignable || { echo "worker2 répond toujours"; return 1; }
       T0=$(ms); echo "worker2 ne répond plus : $(date +%H:%M:%S)"
       attendre 120 worker2_vide || echo "(Swarm n'a pas détecté la panne en 120 s)"
       echo "Panne vue par Swarm après $(duree "$T0" "$(ms)")"
       echo "Ne redémarrez pas encore VM2." ;;
    4) echo; echo ">>> worker1 passe en drain pendant 30 s"
       A_REACTIVER=worker1
       docker node update --availability drain worker1 >/dev/null
       sleep 30
       echo; echo "### redis pendant le drain"
       docker service ps monapp_redis --no-trunc --format 'table {{.Name}}\t{{.Node}}\t{{.CurrentState}}\t{{.Error}}'
       echo; echo "Réponse de l'application : $(curl -s --max-time 10 "$URL")"
       echo; echo ">>> worker1 redevient active"
       T0=$(ms)
       docker node update --availability active worker1 >/dev/null
       A_REACTIVER="" ;;
  esac

  if attendre 240 complet; then
    echo; echo "Temps de retour à l'état voulu : $(duree "$T0" "$(ms)")"
    [ "$N" = 4 ] && echo "(compté depuis le retour de worker1 : avant, redis ne peut pas repartir)"
  else
    echo; echo "État voulu non retrouvé en 240 s"
  fi
  sleep 10   # pour vérifier que le service reste stable
  kill "$MESURE" 2>/dev/null; wait "$MESURE" 2>/dev/null; MESURE=""
  cat "/tmp/bilan$N" | grep -v 'Mesure en cours'
  echo "Compteur après : $(curl -s --max-time 5 "$URL")"

  echo; echo "### Ce qu'a fait Swarm"
  for s in app web redis; do
    docker service ps "monapp_$s" --format 'table {{.Name}}\t{{.Node}}\t{{.DesiredState}}\t{{.CurrentState}}\t{{.Error}}'
  done

  if [ "$N" = 3 ]; then
    echo; echo ">>> Redémarrez VM2 dans VirtualBox. J'attends son retour..."
    attendre 900 noeuds_ok || { echo "worker2 n'est pas revenu"; return 1; }
  fi
  if [ "$N" = 2 ]; then docker node update --availability active worker2 >/dev/null; A_REACTIVER=""; fi

  # Question 5 : un nœud qui revient ne reçoit pas de tâche tout seul
  if [ "$N" = 2 ] || [ "$N" = 3 ]; then
    sleep 20
    echo; echo "### Placement 20 s après le retour de worker2"; placement
  fi
  if [ "$N" != 1 ]; then
    docker service update --force --quiet monapp_app >/dev/null
    echo; echo "### Placement après docker service update --force monapp_app"; placement
  fi
  echo; echo "Test $N terminé. Résultat dans $RAPPORT"
}
# Substitution de processus : lancer reste dans ce shell, le nettoyage fonctionne
lancer > >(tee "$RAPPORT") 2>&1
sleep 0.5
