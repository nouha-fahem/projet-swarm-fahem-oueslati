#!/usr/bin/env bash
# Enregistre les preuves du lot 3 (et les réponses utiles aux questions 3 et 4).
# À lancer sur manager1, une fois la stack déployée.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p preuves

{
  echo "### Répliques attendues : web 2/2, app 3/3, redis 1/1"
  docker stack services monapp
  echo; echo "### Placement des tâches"
  docker stack ps monapp --filter desired-state=running \
    --format 'table {{.Name}}\t{{.Node}}\t{{.CurrentState}}'
} | tee preuves/lot3-services.txt

{
  echo "### Dix appels successifs"
  for _ in $(seq 10); do curl -s --max-time 5 http://192.168.56.10:8080 || echo "pas de réponse"; done
  echo; echo "### Le port 8080 répond sur les trois nœuds"
  for ip in 192.168.56.10 192.168.56.11 192.168.56.12; do
    echo -n "$ip : "; curl -s --max-time 5 "http://$ip:8080" || echo "pas de réponse"
  done
} | tee preuves/lot3-curl.txt

{
  echo "### Question 3 : nœuds qui portent une tâche web"
  docker service ps monapp_web --filter desired-state=running --format '{{.Node}}'
  echo; echo "### Question 4 : mode de répartition et adresses virtuelles de app"
  docker service inspect monapp_app --format '{{.Endpoint.Spec.Mode}} {{json .Endpoint.VirtualIPs}}'
} | tee preuves/lot3-questions.txt
