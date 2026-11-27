# Operations

## Backup

```bash
./scripts/backup.sh .
```

Creates both PostgreSQL dumps, a tarball and SHA-256.

Off-host:

```bash
S3_BUCKET=s3://bucket/prefix ./scripts/backup.sh .
```

## Restore drill

Restore into temporary databases first; verify counts; then document date, duration and result. Never overwrite live data without a verified backup.

## Retention

```bash
./scripts/audit-retention.sh . 365
./scripts/session-cleanup.sh .
```

## Metrics

The Identity Console exposes `/metrics` with `METRICS_TOKEN`. Keycloak telemetry is separate.

## Monitoring

Scrape:

```text
identity_console_up
identity_console_db_up
identity_console_sessions_total
identity_console_audit_events_total
```

Alert on down, DB down, no samples and restart loop.
