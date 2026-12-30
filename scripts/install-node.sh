#!/usr/bin/env bash
# Prépare une VM Ubuntu pour le cluster : Docker, nom de machine, adresse fixe.
# À lancer sur CHAQUE VM, avec le nom et l'adresse de cette VM :
#   ./install-node.sh manager1 192.168.56.10
#   ./install-node.sh worker1  192.168.56.11
#   ./install-node.sh worker2  192.168.56.12
set -euo pipefail   # arrête le script à la première erreur

if [ $# -lt 2 ]; then
  echo "Usage : $0 <nom> <adresse-ip> [carte-reseau]" >&2
  exit 1
fi
NOM="$1"
IP="$2"
CARTE="${3:-enp0s8}"   # carte 2 de VirtualBox (réseau privé hôte)

# 1. curl, puis Docker avec le script officiel, seulement s'ils sont absents
if ! command -v curl >/dev/null; then
  sudo apt-get update
  sudo apt-get install -y curl
fi
if ! command -v docker >/dev/null; then
  curl -fsSL https://get.docker.com -o /tmp/get-docker.sh
  sudo sh /tmp/get-docker.sh
fi
# Permet d'utiliser docker sans sudo (effectif à la prochaine connexion)
sudo usermod -aG docker "$(id -un)"
docker --version

# 2. Pas de veille ni de bureau graphique : un nœud endormi ou trop lent est
# considéré en panne par Swarm (la 2e ligne prend effet au prochain redémarrage)
sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target
sudo systemctl set-default multi-user.target

# 3. Nom de la machine : il doit être unique dans le cluster
sudo hostnamectl set-hostname "$NOM"
sudo sed -i "s/^127\.0\.1\.1.*/127.0.1.1 $NOM/" /etc/hosts

# 4. Adresse fixe sur la carte 2, pour que les nœuds se retrouvent toujours
if ! nmcli -g NAME con show | grep -qx swarm; then
  sudo nmcli con add type ethernet ifname "$CARTE" con-name swarm \
    ipv4.method manual ipv4.addresses "$IP/24" \
    ipv6.method disabled connection.autoconnect-priority 10
fi

# En dernier : une session SSH ouverte sur l'ancienne adresse se coupe ici
echo "Activation de $IP. Reconnectez-vous ensuite avec : ssh $(id -un)@$IP"
sudo nmcli con up swarm
