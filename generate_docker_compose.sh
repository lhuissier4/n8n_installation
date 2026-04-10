#!/bin/bash

# Script: generate-docker-compose.sh

ENV_TYPE="$1"
OUTPUT_FILE="${2:-docker-compose.yaml}"

# Vérification paramètre
if [[ "$ENV_TYPE" != "dev" && "$ENV_TYPE" != "prod" ]]; then
  echo "Usage: $0 [dev|prod] [output_file]"
  exit 1
fi

ENV_FILE="./.env.exemple"

# Vérifie que le fichier existe
if [ ! -f "$ENV_FILE" ]; then
  echo "Fichier $ENV_FILE introuvable"
  exit 1
fi

# Lecture du .env
declare -A envVars

while IFS='=' read -r key value; do
  key="$(echo "$key" | xargs)"
  value="$(echo "$value" | xargs)"

  [[ -z "$key" || "$key" =~ ^# ]] && continue

  envVars["$key"]="$value"
done < "$ENV_FILE"

# Fonction utilitaire
get_env_value() {
  local name="$1"
  local default="${2:-}"

  if [[ -n "${envVars[$name]}" ]]; then
    echo "${envVars[$name]}"
  else
    echo "$default"
  fi
}

# DEV / PROD logique
if [ "$ENV_TYPE" = "dev" ]; then
  N8N_EDITOR_BASE_URL='http://127.0.0.1:${N8N_PORT}/'
  WEBHOOK_URL='http://127.0.0.1:${N8N_PORT}/'

else
  N8N_EDITOR_BASE_URL='${N8N_PROTOCOL}://${N8N_HOST}${N8N_PATH}'
  WEBHOOK_URL='${N8N_PROTOCOL}://${N8N_HOST}${N8N_PATH}'


fi

# Génération YAML
cat > "$OUTPUT_FILE" <<EOF
services:

  postgres:
    image: postgres:15
    restart: always
    environment:
      POSTGRES_USER: \${POSTGRES_USER}
      POSTGRES_PASSWORD: \${POSTGRES_PASSWORD}
      POSTGRES_DB: \${POSTGRES_DB}
    volumes:
      - postgres_data:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U \${POSTGRES_USER} -d \${POSTGRES_DB}"]
      interval: 5s
      timeout: 5s
      retries: 20
      start_period: 40s

  n8n:
    image: n8nio/n8n:latest
    restart: always
    environment:
      N8N_PROTOCOL: \${N8N_PROTOCOL}
      NODE_ENV: production

      N8N_EDITOR_BASE_URL: $N8N_EDITOR_BASE_URL
      WEBHOOK_URL: $WEBHOOK_URL
      N8N_PROXY_HOPS: 1

      DB_TYPE: postgresdb
      DB_POSTGRESDB_HOST: postgres
      DB_POSTGRESDB_PORT: 5432
      DB_POSTGRESDB_DATABASE: \${POSTGRES_DB}
      DB_POSTGRESDB_USER: \${POSTGRES_USER}
      DB_POSTGRESDB_PASSWORD: \${POSTGRES_PASSWORD}

      N8N_RUNNERS_MODE: external
      N8N_RUNNERS_AUTH_TOKEN: \${N8N_RUNNERS_AUTH_TOKEN}
      N8N_RUNNERS_BROKER_LISTEN_ADDRESS: 0.0.0.0
      N8N_RUNNERS_STDLIB_ALLOW: "*"
      N8N_RUNNERS_EXTERNAL_ALLOW: "*"
      N8N_RUNNERS_ALLOW_BUILTIN: "*"
      N8N_RUNNERS_ALLOW_EXTERNAL: "*"

    ports:
      - "\${N8N_PORT}:5678"

    volumes:
      - ./n8n_data:/home/node/.n8n

    depends_on:
      postgres:
        condition: service_healthy

  task-runners:
    build:
      context: .
      dockerfile: Dockerfile.python3.runner
      args:
        PIP_PACKAGES: \${PIP_PACKAGES}
    container_name: n8n-runner
    restart: always
    environment:
      N8N_RUNNERS_TASK_BROKER_URI: http://n8n:5679
      N8N_RUNNERS_AUTH_TOKEN: \${N8N_RUNNERS_AUTH_TOKEN}
    volumes:
      - ./n8n-task-runners.json:/etc/n8n-task-runners.json
    depends_on:
      - n8n

volumes:
  postgres_data:
EOF

echo "docker-compose.yaml généré pour l'environnement: $ENV_TYPE"
