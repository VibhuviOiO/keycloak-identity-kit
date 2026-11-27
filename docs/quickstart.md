# Quickstart

## Localhost, no DNS

This path uses HTTP and `localhost`; no DNS, TLS or Caddy.

```bash
cp .env.local.example .env.local
docker compose --env-file .env.local -f compose/local.yaml up -d
docker compose --env-file .env.local -f compose/local.yaml --profile cli run --rm bootstrap
```

Open:

```text
http://localhost:3000
```

Keycloak admin:

```text
http://localhost:8080/admin
```

The local client config is `config/local/clients.conf`. It uses
`http://localhost:3000` as the redirect/base URL. This stack is local only;
do not expose it.

## Production

## 1. Environment

```bash
cp .env.example .env
```

Set at least:

```bash
APP_URL=https://id.example.com
KEYCLOAK_PUBLIC_URL=https://id.example.com
DB_PASSWORD=...
ACCOUNT_DB_PASSWORD=...
CLIENT_SECRET_ACCOUNT_CENTER=...
CLIENT_SECRET_IDENTITY_CONSOLE_ADMIN=...
ACCOUNT_CENTER_SESSION_SECRET=...
SMTP_HOST=...
SMTP_FROM=...
```

## 2. Start

```bash
docker compose --env-file .env -f compose/single-node.yaml up -d
```

## 3. Bootstrap

```bash
docker compose --env-file .env -f compose/single-node.yaml \
  --profile cli run --rm bootstrap
```

The bootstrap creates/updates:

- realm;
- `account-center` OIDC client;
- `identity-console-admin` service account;
- roles and groups;
- theme.

## 4. Access

```text
https://id.example.com
```

The first realm admin becomes the workspace owner.

## 5. Verify

- login;
- invite a test user;
- complete activation;
- open one app;
- check `/metrics` with the bearer token.
