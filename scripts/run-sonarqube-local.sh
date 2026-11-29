#!/usr/bin/env bash
set -euo pipefail

# Helper script to run SonarQube scanner via Docker against local SonarQube server.
# Usage:
#   SONAR_TOKEN=<your_token> ./scripts/run-sonarqube-local.sh
#   or: ./scripts/run-sonarqube-local.sh <your_token>

TOKEN="${1:-${SONAR_TOKEN:-}}"

if [[ -z "${TOKEN}" ]]; then
  echo "Error: SONAR_TOKEN is required."
  echo "1. Start SonarQube: docker compose -f docker-compose.sonarqube.yml up -d"
  echo "2. Open http://localhost:9000 (default login: admin / admin)"
  echo "3. Create project 'apex-inventory-devops' and generate a project token"
  echo "4. Run: SONAR_TOKEN=<token> ./scripts/run-sonarqube-local.sh"
  exit 1
fi

export SONAR_TOKEN="${TOKEN}"

echo "Ensuring SonarQube server and database are running..."
docker compose -f docker-compose.sonarqube.yml up -d

echo "Running SonarScanner container against http://sonarqube:9000..."
docker compose -f docker-compose.sonarqube.yml --profile scan run --rm sonar-scanner
