#!/usr/bin/env bash
# Usage: deploy.sh backend|frontend <image-tag>
# Runs on the VPS in /opt/brainspark. Called by the GitHub Actions workflows.
set -euo pipefail

SERVICE="${1:?service: backend|frontend}"
TAG="${2:?image tag}"
cd /opt/brainspark

set_env() {
  # Replace KEY=... in .env, or append it if missing.
  if grep -q "^$1=" .env; then
    sed -i "s|^$1=.*|$1=$2|" .env
  else
    echo "$1=$2" >> .env
  fi
}

case "$SERVICE" in
  backend)
    set_env BACKEND_TAG "$TAG"
    docker compose pull web worker
    # Migrations run before the new code starts serving traffic.
    docker compose run --rm web bin/rails db:migrate
    # Caddy serves HTTPS and routes both domains; it must be running for the health check.
    docker compose up -d web worker caddy
    # Wait for the app to answer through Caddy, then fail the deploy if it doesn't.
    API_DOMAIN="$(grep '^API_DOMAIN=' .env | cut -d= -f2-)"
    curl -fsS --retry 15 --retry-delay 4 --retry-all-errors "https://${API_DOMAIN}/up"
    echo
    ;;
  frontend)
    set_env FRONTEND_TAG "$TAG"
    docker compose pull frontend
    docker compose up -d frontend
    ;;
  *)
    echo "Unknown service: $SERVICE" >&2
    exit 1
    ;;
esac

docker image prune -f >/dev/null
docker compose ps
