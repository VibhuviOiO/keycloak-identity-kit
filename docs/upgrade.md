# Upgrade

1. Read the Keycloak upgrade notes.
2. Back up Keycloak and account databases.
3. Update `versions.env`.
4. Pull images by exact tag.
5. Start one replica first.
6. Check login, admin, app SSO and metrics.
7. Roll back by restoring the database, not by running an older Keycloak on a migrated schema.

Version matrix is in `versions.env`.
