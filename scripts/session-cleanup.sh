#!/usr/bin/env bash
# Remove expired account-center sessions. Keycloak expires its own sessions.
# Usage: ./scripts/session-cleanup.sh [compose-dir]
set -euo pipefail
STACK_DIR="${1:-.}"
cd "$STACK_DIR"
docker compose exec -T account-db psql -U account_center -d account_center -v ON_ERROR_STOP=1 <<'SQL'
DELETE FROM sessions WHERE expires_at < (extract(epoch FROM now()) * 1000)::bigint;
SQL
echo "Expired account-center sessions removed."
