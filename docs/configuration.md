# Configuration

## Core

| Variable | Purpose |
|---|---|
| `KEYCLOAK_PUBLIC_URL` | Public Keycloak/issuer URL |
| `APP_URL` | Public Identity Console URL |
| `REALM` | Realm name |
| `DB_PASSWORD` | Keycloak Postgres password |
| `ACCOUNT_DB_PASSWORD` | Account Postgres password |
| `CLIENT_SECRET_ACCOUNT_CENTER` | OIDC client secret |
| `CLIENT_SECRET_IDENTITY_CONSOLE_ADMIN` | Admin service secret |
| `ACCOUNT_CENTER_SESSION_SECRET` | Session encryption |

## E-mail

```bash
SMTP_HOST=smtp.example.com
SMTP_PORT=587
SMTP_STARTTLS=true
SMTP_SSL=false
SMTP_FROM=no-reply@example.com
SMTP_USER=...
SMTP_PASS=...
```

## Branding

```bash
BRAND_NAME="Identity Console for Keycloak"
BRAND_TAGLINE="Account center and simplified admin for Keycloak"
BRAND_COLOR="#2563eb"
```

## Signup

```bash
ALLOW_SELF_SIGNUP=false
SIGNUP_EMAIL_DOMAINS=
SIGNUP_AUTO_OWNER=false
```

Enable signup only with a domain allow-list.

## Images

```bash
IDENTITY_CONSOLE_VERSION=1.0.0
KEYCLOAK_LOGIN_THEME_VERSION=1.0.0
KEYCLOAK_VERSION=26.8.2
```
