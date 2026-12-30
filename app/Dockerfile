FROM python:3.12-slim
WORKDIR /app

# Les dépendances d'abord : cette couche est partagée par les trois versions
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# L'application ne tourne pas en root
RUN useradd --create-home appuser
COPY . .

# Valeurs choisies à la construction (docker build --build-arg ...)
ARG APP_VERSION=2.0
ARG APP_MESSAGE=Bonjour
ARG HEALTH_CODE=200
ENV APP_VERSION=$APP_VERSION APP_MESSAGE=$APP_MESSAGE HEALTH_CODE=$HEALTH_CODE

USER appuser
EXPOSE 5000

# Swarm s'appuie sur ce test pour savoir si une tâche est saine
HEALTHCHECK --interval=5s --timeout=3s --start-period=5s --retries=3 CMD python -c "import urllib.request as u; u.urlopen('http://localhost:5000/health')" || exit 1
CMD ["python", "app.py"]
