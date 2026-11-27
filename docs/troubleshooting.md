# Troubleshooting

## Bootstrap did not create the client

Check:

- Keycloak is healthy;
- `KEYCLOAK_INTERNAL_URL` is reachable;
- admin username/password;
- config files mounted at `/config`.

## Login redirects to signed-out

Check `APP_URL`, issuer, redirect URI and proxy headers.

## Mail not sent

Check SMTP host/port/TLS and Keycloak SMTP configuration. Mailpit is dev-only.

## Admin API unavailable

The service account needs realm-management roles and the `kc-admin-api` scope.

## Image pull fails

Check the tag in `versions.env`; do not use `latest`.
