import os
import socket
import redis
from flask import Flask

app = Flask(__name__)

# Réglages donnés par l'image (voir le Dockerfile) : ils changent selon la version
VERSION = os.getenv("APP_VERSION", "inconnue")
MESSAGE = os.getenv("APP_MESSAGE", "Bonjour")
CODE_SANTE = int(os.getenv("HEALTH_CODE", "200"))  # 500 dans la version 2.2


def lire_mot_de_passe():
    """Lit le mot de passe Redis dans le fichier du secret Swarm (lot 6)."""
    chemin = os.getenv("REDIS_PASSWORD_FILE")
    if not chemin:
        return None  # pas de secret configuré : connexion sans mot de passe
    with open(chemin) as fichier:
        return fichier.read().strip()


base = redis.Redis(
    host=os.getenv("REDIS_HOST", "redis"),
    port=6379,
    password=lire_mot_de_passe(),
    socket_connect_timeout=2,
    socket_timeout=2,  # ne pas rester bloqué si Redis tombe
)


@app.route("/")
def index():
    try:
        n = base.incr("visites")
    except redis.exceptions.RedisError:
        return f"Conteneur {socket.gethostname()} : base Redis injoignable\n", 503
    return f"{MESSAGE} depuis le conteneur {socket.gethostname()} (version {VERSION}) - visites : {n}\n"


@app.route("/health")
def health():
    # Ne teste pas Redis : une panne de la base ne doit pas faire redémarrer app
    if CODE_SANTE == 200:
        return "OK\n"
    return "KO\n", CODE_SANTE


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000)
