#!/usr/bin/env bash
# Manual, portable backup of both Postgres databases.
# Usage: ./scripts/backup.sh [compose-dir] [output-dir]
# Optional off-host copy: S3_BUCKET=s3://bucket/prefix ./scripts/backup.sh
set -euo pipefail

STACK_DIR="${1:-.}"
OUT_DIR="${2:-backups}"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cd "$STACK_DIR"
mkdir -p "$OUT_DIR"

echo "Backing up Keycloak database"
docker compose exec -T db pg_dump -U "${KEYCLOAK_DB_USER:-keycloak}" -d "${KEYCLOAK_DB_NAME:-keycloak}" -Fc > "$WORK/keycloak.dump"

echo "Backing up account-center database"
docker compose exec -T account-db pg_dump -U "${ACCOUNT_DB_USER:-account_center}" -d "${ACCOUNT_DB_NAME:-account_center}" -Fc > "$WORK/account-center.dump"

# The Keycloak dump contains realm, clients, users, roles and credentials.
ARCHIVE="$OUT_DIR/identity-console-$STAMP.tar.gz"
tar -czf "$ARCHIVE" -C "$WORK" keycloak.dump account-center.dump
if command -v sha256sum >/dev/null; then
  sha256sum "$ARCHIVE" > "$ARCHIVE.sha256"
else
  shasum -a 256 "$ARCHIVE" > "$ARCHIVE.sha256"
fi

echo "Wrote $ARCHIVE"
cat "$ARCHIVE.sha256"

if [ -n "${S3_BUCKET:-}" ]; then
  command -v aws >/dev/null || { echo "aws CLI is not installed" >&2; exit 1; }
  aws s3 cp "$ARCHIVE" "$S3_BUCKET/" --only-show-errors
  aws s3 cp "$ARCHIVE.sha256" "$S3_BUCKET/" --only-show-errors
  echo "Uploaded to $S3_BUCKET/"
fi
