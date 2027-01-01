# monapp en haute disponibilité avec Docker Swarm

**Vidéo de démonstration : https://drive.google.com/drive/folders/1oVsaB0rY9PbOATQSE1sYb_wk9RpJct2w?usp=sharing**

Auteures : Nouha Fahem et Oumaima Oueslati

monapp est un compteur de visites : nginx (point d'entrée), Flask (application) et Redis (données). Il est déployé sur un cluster Swarm de trois machines. Il survit à la panne d'une machine et se met à jour sans coupure.

| Service | Image | Répliques | Placement | Réseaux |
|---|---|---|---|---|
| web | nginx:1.27-alpine | 2 | un par nœud au maximum | frontnet |
| app | monapp:2.0 / 2.1 | 3 | réparties sur le cluster | frontnet, backnet |
| redis | redis:7-alpine | 1 | nœud étiqueté `db=true` (worker1) | backnet (chiffré) |
| registry | registry:2 | 1 | manager1 | ingress (port 5000) |

## 1. Prérequis

- VirtualBox et un PC avec 8 Go de RAM au minimum (16 Go conseillés).
- Trois VM **Ubuntu Desktop** avec un utilisateur `sudo` et un accès à Internet. Nous avons utilisé la version 25.04. Le script `install-node.sh` donne l'adresse fixe avec `nmcli` (NetworkManager), présent sur Ubuntu Desktop. Sur Ubuntu Server, où `nmcli` est absent par défaut, il installe Docker et donne le nom, puis s'arrête : donnez alors l'adresse fixe de la carte 2 avec netplan.
- Le même nom d'utilisateur sur les trois VM. Remplacez `vboxuser` par le vôtre dans les commandes.

| VM | Adresse | RAM | vCPU |
|---|---|---|---|
| manager1 | 192.168.56.10 | 2 Go | 1 |
| worker1 | 192.168.56.11 | 1,5 Go | 1 |
| worker2 | 192.168.56.12 | 1,5 Go | 1 |

Réseau de chaque VM dans VirtualBox : carte 1 en **NAT**, carte 2 en **Réseau privé hôte** (`192.168.56.1/24`), avec des adresses MAC différentes. La carte 2 doit s'appeler `enp0s8` dans Ubuntu ; sinon, donnez son nom en troisième argument de `install-node.sh`.

Installez SSH sur chaque VM, puis notez l'adresse de la carte 2 :

```bash
sudo apt update && sudo apt install -y openssh-server
ip -br a
```

## 2. Préparer les trois machines

Depuis le poste hôte, dans le dossier du projet, copiez le script sur chaque VM :

```bash
scp scripts/install-node.sh vboxuser@<adresse actuelle>:
```

Puis, sur chaque VM, lancez la ligne qui lui correspond :

```bash
bash install-node.sh manager1 192.168.56.10
bash install-node.sh worker1  192.168.56.11
bash install-node.sh worker2  192.168.56.12
```

Le script installe Docker, désactive la veille et le bureau graphique, donne le nom et l'adresse fixe. La session SSH se coupe à la fin, car l'adresse change. Redémarrez ensuite chaque VM :

```bash
sudo reboot
```

## 3. Créer le cluster et le registry

Depuis le poste hôte, copiez le projet sur manager1 :

```bash
ssh vboxuser@192.168.56.10 "mkdir -p projet-swarm"
scp -r app nginx scripts docker-stack.yml docker-stack-outils.yml vboxuser@192.168.56.10:projet-swarm/
```

Sur **manager1** :

```bash
cd ~/projet-swarm
bash scripts/init-cluster.sh
```

Le script affiche une commande `docker swarm join ...` et attend. Collez-la sur **worker1** et **worker2**. Il pose ensuite l'étiquette `db=true` sur worker1 et lance le registry.

## 4. Déployer l'application

Sur **manager1**, une seule commande :

```bash
bash scripts/deploy.sh
```

Elle construit l'image 2.0 et l'envoie dans le registry, crée le secret `redis_password` (valeur aléatoire, jamais affichée), puis déploie la stack monapp et la stack outils (Visualizer). Pour déployer une autre version : `bash scripts/deploy.sh 2.1`.

## 5. Vérifier

```bash
docker node ls                    # trois nœuds Ready
docker stack services monapp      # app 3/3, redis 1/1, web 2/2
curl http://192.168.56.10:8080    # répond aussi sur .11 et .12
bash scripts/preuves-lot3.sh      # répliques, répartition, compteur
bash scripts/preuves-lot6.sh      # secret, réseau chiffré, utilisateur non root
```

La page http://192.168.56.10:8081 (Visualizer) montre les conteneurs de chaque machine en direct.

Redis refuse une connexion sans mot de passe (à lancer sur worker1) :

```bash
docker exec $(docker ps -q -f name=monapp_redis) redis-cli incr visites
# NOAUTH Authentication required.
```

## 6. Refaire les tests

Sur **manager1**. Les résultats sont enregistrés dans `preuves/`.

| Commande | Test |
|---|---|
| `bash scripts/test-panne.sh 1` | Conteneur supprimé (suivre la consigne affichée) |
| `bash scripts/test-panne.sh 2` | worker2 en maintenance |
| `bash scripts/test-panne.sh 3` | worker2 éteint brutalement (à couper dans VirtualBox) |
| `bash scripts/test-panne.sh 4` | worker1, qui porte Redis, en maintenance |
| `bash scripts/test-maj.sh 2.1` | Mise à jour sans coupure |
| `bash scripts/test-maj.sh 2.2` | Version défaillante, rollback automatique |
| `bash scripts/test-maj.sh stop-first` | Comparaison pour la question 7 |
| `bash scripts/mesure.sh` | Boucle de mesure seule (Ctrl + C pour le bilan) |

## 7. Nettoyer

Sur manager1, supprimer l'application (le compteur est conservé) :

```bash
docker stack rm monapp
```

Tout supprimer, **y compris les données** :

```bash
# sur manager1
docker stack rm monapp outils
docker service rm registry
docker secret rm redis_password
# sur worker1, une fois la stack arrêtée
docker volume rm monapp_compteur-data
# sur worker1 et worker2
docker swarm leave
# sur manager1, en dernier
docker volume rm registry-data
docker swarm leave --force
```

## 8. En cas de problème

| Symptôme | Solution |
|---|---|
| Redis reste en `Pending` | worker1 est `Down` ou n'a pas l'étiquette : `docker node ls`, puis relancer `init-cluster.sh` |
| nginx redémarre au début (`host not found in upstream`) | Normal : il attend le service app et se relance seul |
| Des nœuds passent en `Down` sans raison | VM trop lentes : fermer des applications, vérifier la RAM libre du PC, ne pas réduire les fenêtres des VM |

## Intégration continue

À chaque commit sur `main`, la GitHub Action `.github/workflows/monapp.yml` vérifie les scripts et les stacks, teste l'application avec un Redis protégé, puis publie les images 2.0, 2.1 et 2.2 sur `ghcr.io`. Le déploiement du cluster n'en dépend pas : il utilise son propre registry.

## Contenu du dépôt

```
app/               application Flask et Dockerfile
nginx/nginx.conf   reverse proxy
docker-stack.yml   la stack complète et commentée
docker-stack-outils.yml   Visualizer (bonus)
scripts/           installation, cluster, déploiement, mesures et tests
preuves/           sorties de commandes et captures, par lot
rapport.pdf        rapport
```
