#!/usr/bin/env bash
# Crée le cluster Swarm, pose l'étiquette db=true sur worker1, lance le registry.
# À lancer sur manager1. Peut être relancé sans danger.
set -euo pipefail

IP_MANAGER="${1:-192.168.56.10}"
NOEUD_DB="${2:-worker1}"

# 1. Création du cluster, seulement si cette machine n'en fait pas déjà partie.
# --advertise-addr : adresse que les autres nœuds utiliseront. Sans elle, Docker
# pourrait choisir la carte NAT (10.0.2.15), identique sur les trois VM.
if [ "$(docker info --format '{{.Swarm.LocalNodeState}}')" != "active" ]; then
  docker swarm init --advertise-addr "$IP_MANAGER"
fi

# 2. Attente des deux workers
if [ "$(docker node ls -q | wc -l)" -lt 3 ]; then
  echo "Collez cette commande sur worker1 et worker2 (jeton confidentiel) :"
  docker swarm join-token worker
  echo "En attente des workers (Ctrl + C pour arrêter)..."
  until [ "$(docker node ls -q | wc -l)" -ge 3 ]; do sleep 2; done
fi

# 3. Étiquette : Redis sera placé sur ce nœud, là où se trouve son volume
docker node update --label-add db=true "$NOEUD_DB"

# 4. Registry privé, seulement s'il n'existe pas déjà.
# Contraint sur le manager, avec un volume : les images restent au même endroit
# et survivent au remplacement du conteneur.
if ! docker service inspect registry >/dev/null 2>&1; then
  docker service create --name registry \
    --publish published=5000,target=5000 \
    --constraint node.role==manager \
    --mount type=volume,src=registry-data,dst=/var/lib/registry \
    registry:2
fi

# 5. Vérification
docker node ls
docker node inspect "$NOEUD_DB" --format '{{ .Spec.Labels }}'
