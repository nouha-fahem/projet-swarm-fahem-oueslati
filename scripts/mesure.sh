#!/usr/bin/env bash
# Mesure la disponibilité : appelle l'application toutes les 0,2 s et compte
# les erreurs. Ctrl + C pour arrêter et voir le bilan.
#   ./mesure.sh                    (enregistre dans preuves/mesure.log)
#   ./mesure.sh lot5-maj-2.1.log   (autre nom de fichier)
set -uo pipefail
cd "$(dirname "$0")/.."
mkdir -p preuves
URL="${URL:-http://192.168.56.10:8080}"
LOG="preuves/${1:-mesure.log}"
: > "$LOG"

bilan() {
  # Une requête réussie renvoie 200. 000 = aucune réponse en 2 secondes
  awk '{ total++ }
       $2 != 200 { err++; if (!debut) debut = $1; fin = $1 }
       END { printf "Requêtes en erreur / total : %d / %d\n", err, total
             if (err) printf "Première erreur : %s, dernière : %s\n", debut, fin }' "$LOG"
  exit 0
}
trap bilan INT TERM

echo "Mesure en cours sur $URL"
while true; do
  code=$(curl -s -o /dev/null --max-time 2 -w '%{http_code}' "$URL")
  echo "$(date +%H:%M:%S.%3N) $code" >> "$LOG"
  sleep 0.2
done
