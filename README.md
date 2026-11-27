# Keycloak Identity Kit

Docs: [Quickstart](docs/quickstart.md) · [Operations](docs/operations.md) · [HA](docs/ha.md) · [Screenshots](docs/screenshots.md).

Deployment kit for **Identity Console for Keycloak**.

This repository does not contain app or theme source. It pulls:

```text
vibhuvioio/keycloak-login-theme:26.8.2
vibhuvioio/identity-console:1.0.0
```

Versions are pinned in [`versions.env`](versions.env).

## Localhost, no DNS

```bash
cp .env.local.example .env.local
docker compose --env-file .env.local -f compose/local.yaml up -d
docker compose --env-file .env.local -f compose/local.yaml --profile cli run --rm bootstrap
```

Open `http://localhost:3000`. No DNS, TLS or Caddy.

## Single node

```bash
cp .env.example .env
docker compose --env-file ../.env -f compose/single-node.yaml up -d
```

Then run the bootstrap profile after the first start:

```bash
docker compose --env-file ../.env -f compose/single-node.yaml --profile cli run --rm bootstrap
```

## What belongs here

- Compose and Helm;
- realm bootstrap and client/group config;
- Postgres/SMTP/Valkey wiring;
- backup/restore scripts;
- HA profile;
- monitoring and upgrade matrix;
- E2E tests against published image tags.

## What does not belong here

- Next.js application source;
- theme React source;
- duplicated business logic.

## Status

This is a starter kit. It has not been end-to-end tested from this repository. Use the
single-company runbook and run the restore/HA drills before production.
