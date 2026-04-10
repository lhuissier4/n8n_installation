# Script: generate-docker-compose.ps1

param (
    [string]$EnvFile = ".env",
    [string]$OutputFile = "docker-compose.yaml"
)

# Vérifie que le fichier existe
if (!(Test-Path $EnvFile)) {
    Write-Error "Fichier .env introuvable"
    exit 1
}

# Lecture du .env
$envVars = @{}

Get-Content $EnvFile | ForEach-Object {
    $_ = $_.Trim()

    if ($_ -eq "" -or $_.StartsWith("#")) {
        return
    }

    $parts = $_ -split "=", 2
    if ($parts.Count -eq 2) {
        $envVars[$parts[0].Trim()] = $parts[1].Trim()
    }
}

function Get-EnvValue {
    param (
        [string]$Name,
        [string]$Default = ""
    )
    if ($envVars.ContainsKey($Name)) {
        return $envVars[$Name]
    }
    return $Default
}

# Logique DEV / PROD
$devLocal = (Get-EnvValue "DEV_LOCAL" "true").ToLower() -eq "true"

if ($devLocal) { # ne marche que en http
    
    $N8N_EDITOR_BASE_URL = "`${N8N_PROTOCOL}://`${N8N_HOST}:`${N8N_PORT}`${N8N_PATH}"
    $WEBHOOK_URL = "`${N8N_PROTOCOL}://`${N8N_HOST}:`${N8N_PORT}`${N8N_PATH}"
    $N8N_ENV_VARS =@"

      N8N_HOST: localhost
      N8N_PATH: /
      N8N_PROTOCOL: http
"@
}
else {
    $N8N_ENV_VARS=@"

      N8N_HOST: `${N8N_HOST}
      N8N_PATH: `${N8N_PATH}
      N8N_PROTOCOL: `${N8N_PROTOCOL}
"@
    $N8N_EDITOR_BASE_URL = "`${N8N_PROTOCOL}://`${N8N_HOST}`${N8N_PATH}"
    $WEBHOOK_URL         = "`${N8N_PROTOCOL}://`${N8N_HOST}`${N8N_PATH}"
}

# Génération YAML
$compose = @"
services:

  postgres:
    image: postgres:15
    restart: always
    environment:
      POSTGRES_USER: `${POSTGRES_USER}
      POSTGRES_PASSWORD: `${POSTGRES_PASSWORD}
      POSTGRES_DB: `${POSTGRES_DB}
    volumes:
      - postgres_data:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U `${POSTGRES_USER} -d `${POSTGRES_DB}"]
      interval: 5s
      timeout: 5s
      retries: 20
      start_period: 40s

  n8n:
    image: n8nio/n8n:latest
    restart: always
    environment:$N8N_ENV_VARS
      N8N_PORT: `${N8N_PORT}
      NODE_ENV: production

      N8N_EDITOR_BASE_URL: $N8N_EDITOR_BASE_URL
      WEBHOOK_URL: $WEBHOOK_URL
      N8N_PROXY_HOPS: 1

      DB_TYPE: postgresdb
      DB_POSTGRESDB_HOST: postgres
      DB_POSTGRESDB_PORT: 5432
      DB_POSTGRESDB_DATABASE: `${POSTGRES_DB}
      DB_POSTGRESDB_USER: `${POSTGRES_USER}
      DB_POSTGRESDB_PASSWORD: `${POSTGRES_PASSWORD}

      N8N_RUNNERS_MODE: external
      N8N_RUNNERS_AUTH_TOKEN: `${N8N_RUNNERS_AUTH_TOKEN}
      N8N_RUNNERS_BROKER_LISTEN_ADDRESS: 0.0.0.0
      N8N_RUNNERS_STDLIB_ALLOW: "*"
      N8N_RUNNERS_EXTERNAL_ALLOW: "*"
      N8N_RUNNERS_ALLOW_BUILTIN: "*"
      N8N_RUNNERS_ALLOW_EXTERNAL: "*"

    ports:
      - "`${N8N_PORT}:5678"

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
        PIP_PACKAGES: `${PIP_PACKAGES}
    container_name: n8n-runner
    restart: always
    environment:
      N8N_RUNNERS_TASK_BROKER_URI: http://n8n:5679
      N8N_RUNNERS_AUTH_TOKEN: `${N8N_RUNNERS_AUTH_TOKEN}
    volumes:
      - ./n8n-task-runners.json:/etc/n8n-task-runners.json
    depends_on:
      - n8n

volumes:
  postgres_data:
"@

Set-Content -Path $OutputFile -Value $compose -Encoding UTF8

Write-Host "docker-compose.yml généré avec succès."

