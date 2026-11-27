#!/usr/bin/env bash
# Manual/scheduled audit retention. Run from the generated stack directory.
# Usage: ./scripts/audit-retention.sh [compose-dir] [days]
# This deletes rows. Export first if the rows are evidence or under legal hold.
set -euo pipefail

STACK_DIR="${1:-.}"
DAYS="${2:-${AUDIT_RETENTION_DAYS:-365}}"
if ! [[ "$DAYS" =~ ^[0-9]+$ ]] || [ "$DAYS" -lt 30 ]; then
  echo "Refusing: retention must be an integer >= 30 days" >&2
  exit 2
fi
cd "$STACK_DIR"

docker compose exec -T account-db psql -U account_center -d account_center -v ON_ERROR_STOP=1 -v days="$DAYS" <<'SQL'
SELECT count(*) AS old_events
FROM audit_events
WHERE created_at < (extract(epoch FROM now()) * 1000 - (:days)::bigint * 86400000);

INSERT INTO audit_events
  (actor_id, actor_email, action, result, metadata_json, created_at, workspace_id)
VALUES
  ('system', 'system@local', 'system.audit.retention', 'ok',
   json_build_object('days', :days)::text,
   (extract(epoch FROM now()) * 1000)::bigint, 'default');

DELETE FROM audit_events
WHERE created_at < (extract(epoch FROM now()) * 1000 - (:days)::bigint * 86400000);
SQL

echo "Audit retention complete: ${DAYS} days"
