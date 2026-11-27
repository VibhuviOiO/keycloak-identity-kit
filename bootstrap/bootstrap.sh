#!/bin/bash
# Configures one Keycloak realm from environment variables and three plain config files. Idempotent: creates what
# is missing, updates what exists, never deletes. Runs inside the Keycloak image (kcadm.sh; bash builtins only,
# the image has no grep/head/jq). Never prints secrets.
#
#   /config/clients.conf  clientId|Name|base URL|public|confidential|service|roles a,b,c|service roles client:role,...
#   /config/groups.conf   group|client:role client:role ...
#   /config/users.conf    username|email|first name|last name|group,group     (local users; skipped with LDAP)
# Sign-up (REGISTRATION, VERIFY_EMAIL, DEFAULT_GROUPS) and social login (IDP_GOOGLE_*, IDP_MICROSOFT_*, IDP_GITHUB_*)
# are switched on from the environment.
set -euo pipefail

KC=/opt/keycloak/bin/kcadm.sh
R="${REALM:?REALM is required}"
CONFIG="${CONFIG_DIR:-/config}"

log() { echo "[bootstrap] $*"; }
is_true() { [[ "${1,,}" == "true" || "$1" == "1" || "${1,,}" == "yes" ]]; }
trim() { local s="$1"; s="${s#"${s%%[![:space:]]*}"}"; echo "${s%"${s##*[![:space:]]}"}"; }
# JSON string body (backslash, quote, control characters)
jstr() { local s="$1"; s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\n'/\\n}"; s="${s//$'\r'/}"; s="${s//$'\t'/\\t}"; printf '%s' "$s"; }
# id of the first row of a kcadm query, or empty
first_id() { local out; out=$("$KC" get "$@" --fields id --format csv --noquotes 2>/dev/null) || true; echo "${out%%$'\n'*}"; }
# id of a client scope by exact name (the client-scopes query does not filter by name reliably)
client_scope_id() {
  local name="$1" line id cname
  while IFS=, read -r id cname; do
    [ "$cname" = "$name" ] && { echo "$id"; return 0; }
  done < <("$KC" get client-scopes -r "$R" --fields id,name --format csv --noquotes)
}
# lines of a config file without blanks; fields split on |
rows() { [ -f "$1" ] || return 0; local line; while IFS= read -r line || [ -n "$line" ]; do line=$(trim "$line"); [ -n "$line" ] && echo "$line"; done <"$1"; }
# CLIENT_SECRET_<CLIENT_ID upper-cased, non-alphanumerics as _>
secret_for() { local v="${1^^}"; v="${v//[^A-Z0-9]/_}"; v="CLIENT_SECRET_${v}"; echo "${!v:-}"; }

# ---------- admin login ----------
URL="${KEYCLOAK_INTERNAL_URL:-http://keycloak:8080}"
log "waiting for Keycloak at ${URL}"
for ((i = 1; i <= 100; i++)); do
  if "$KC" config credentials --server "$URL" --realm master \
       --user "${KC_BOOTSTRAP_ADMIN_USERNAME:?}" --password "${KC_BOOTSTRAP_ADMIN_PASSWORD:?}" >/dev/null 2>&1; then
    break
  fi
  [ "$i" -eq 100 ] && { log "Keycloak not reachable"; exit 1; }
  sleep 3
done

# ---------- realm ----------
if ! "$KC" get "realms/${R}" >/dev/null 2>&1; then
  log "creating realm ${R}"
  "$KC" create realms -s realm="${R}" -s enabled=true
fi
registration=false; is_true "${REGISTRATION:-false}" && registration=true
verify=false
if is_true "${VERIFY_EMAIL:-false}"; then
  if [ -n "${SMTP_HOST:-}" ]; then verify=true; else log "WARN VERIFY_EMAIL needs SMTP_HOST: left off"; fi
fi
emailuser=false; is_true "${REGISTRATION_EMAIL_AS_USERNAME:-false}" && emailuser=true
reset=false
if is_true "${PASSWORD_RESET:-false}"; then
  if [ -n "${SMTP_HOST:-}" ]; then reset=true; else log "WARN PASSWORD_RESET needs SMTP_HOST: left off"; fi
fi
cat <<EOF | "$KC" update "realms/${R}" -f -
{
  "displayName": "$(jstr "${REALM_DISPLAY_NAME:-$R}")",
  "loginWithEmailAllowed": true,
  "registrationAllowed": ${registration},
  "registrationEmailAsUsername": ${emailuser},
  "verifyEmail": ${verify},
  "rememberMe": true,
  "resetPasswordAllowed": ${reset},
  "loginTheme": "$(jstr "${LOGIN_THEME:-}")",
  "accountTheme": "$(jstr "${ACCOUNT_THEME:-}")",
  "passwordPolicy": "$(jstr "${PASSWORD_POLICY:-length(12) and notUsername and notEmail and maxLength(128)}")",
  "ssoSessionIdleTimeout": ${SSO_IDLE_SECONDS:-28800},
  "ssoSessionMaxLifespan": ${SSO_MAX_SECONDS:-86400}
}
EOF

# ---------- e-mail (password reset, verification) ----------
if [ -n "${SMTP_HOST:-}" ]; then
  log "e-mail via ${SMTP_HOST}:${SMTP_PORT:-587}"
  auth=false; [ -n "${SMTP_USER:-}" ] && auth=true
  cat <<EOF | "$KC" update "realms/${R}" -f -
{
  "smtpServer": {
    "host": "$(jstr "$SMTP_HOST")", "port": "$(jstr "${SMTP_PORT:-587}")",
    "from": "$(jstr "${SMTP_FROM:?SMTP_FROM is required with SMTP_HOST}")", "fromDisplayName": "$(jstr "${SMTP_FROM_NAME:-${REALM_DISPLAY_NAME:-$R}}")",
    "starttls": "${SMTP_STARTTLS:-true}", "ssl": "${SMTP_SSL:-false}", "auth": "${auth}",
    "user": "$(jstr "${SMTP_USER:-}")", "password": "$(jstr "${SMTP_PASSWORD:-}")"
  }
}
EOF
fi

# ---------- two-step verification ----------
totp=false; is_true "${REQUIRE_TOTP:-false}" && totp=true
"$KC" update "authentication/required-actions/CONFIGURE_TOTP" -r "$R" -s enabled=true -s defaultAction=${totp} >/dev/null
log "two-step verification for new users: ${totp}"

# ---------- LDAP user federation (optional) ----------
LDAP_GROUPS=false
if is_true "${LDAP_ENABLED:-false}"; then
  REALM_ID=$("$KC" get "realms/${R}" --fields id --format csv --noquotes)
  ldap_json() {
    cat <<EOF
{
  "name": "ldap",
  "providerId": "ldap",
  "providerType": "org.keycloak.storage.UserStorageProvider",
  "parentId": "${REALM_ID}",
  "config": {
    "enabled": ["true"], "priority": ["0"],
    "vendor": ["$(jstr "${LDAP_VENDOR:-other}")"],
    "editMode": ["$(jstr "${LDAP_EDIT_MODE:-READ_ONLY}")"],
    "importEnabled": ["true"], "syncRegistrations": ["false"],
    "usePasswordModifyExtendedOp": ["true"],
    "connectionUrl": ["$(jstr "${LDAP_URL:?LDAP_URL is required}")"],
    "authType": ["simple"],
    "bindDn": ["$(jstr "${LDAP_BIND_DN:?}")"],
    "bindCredential": ["$(jstr "${LDAP_BIND_PASSWORD:?}")"],
    "usersDn": ["$(jstr "${LDAP_USERS_DN:?}")"],
    "usernameLDAPAttribute": ["$(jstr "${LDAP_USERNAME_ATTRIBUTE:-uid}")"],
    "rdnLDAPAttribute": ["$(jstr "${LDAP_RDN_ATTRIBUTE:-uid}")"],
    "uuidLDAPAttribute": ["$(jstr "${LDAP_UUID_ATTRIBUTE:-entryUUID}")"],
    "userObjectClasses": ["$(jstr "${LDAP_USER_OBJECT_CLASSES:-inetOrgPerson}")"],
    "searchScope": ["2"], "pagination": ["true"], "connectionPooling": ["true"],
    "useTruststoreSpi": ["always"], "trustEmail": ["true"],
    "validatePasswordPolicy": ["$([ "${LDAP_EDIT_MODE:-READ_ONLY}" = WRITABLE ] && echo true || echo false)"],
    "cachePolicy": ["DEFAULT"], "batchSizeForSync": ["1000"],
    "fullSyncPeriod": ["86400"], "changedSyncPeriod": ["900"]
  }
}
EOF
  }
  LDAP_ID=$(first_id components -r "$R" -q name=ldap -q type=org.keycloak.storage.UserStorageProvider)
  if [ -z "$LDAP_ID" ]; then
    log "creating LDAP federation (${LDAP_URL})"
    ldap_json | "$KC" create components -r "$R" -f -
    LDAP_ID=$(first_id components -r "$R" -q name=ldap -q type=org.keycloak.storage.UserStorageProvider)
  else
    log "updating LDAP federation"
    ldap_json | "$KC" update "components/${LDAP_ID}" -r "$R" -f -
  fi

  if [ -n "${LDAP_GROUPS_DN:-}" ]; then
    LDAP_GROUPS=true
    group_mapper_json() {
      cat <<EOF
{
  "name": "groups",
  "providerId": "group-ldap-mapper",
  "providerType": "org.keycloak.storage.ldap.mappers.LDAPStorageMapper",
  "parentId": "${LDAP_ID}",
  "config": {
    "groups.dn": ["$(jstr "$LDAP_GROUPS_DN")"],
    "group.name.ldap.attribute": ["cn"],
    "group.object.classes": ["$(jstr "${LDAP_GROUP_OBJECT_CLASS:-groupOfNames}")"],
    "membership.ldap.attribute": ["$(jstr "${LDAP_GROUP_MEMBER_ATTRIBUTE:-member}")"],
    "membership.attribute.type": ["DN"],
    "membership.user.ldap.attribute": ["$(jstr "${LDAP_USERNAME_ATTRIBUTE:-uid}")"],
    "preserve.group.inheritance": ["false"], "ignore.missing.groups": ["true"],
    "mode": ["$(jstr "${LDAP_GROUP_MODE:-READ_ONLY}")"],
    "user.roles.retrieve.strategy": ["LOAD_GROUPS_BY_MEMBER_ATTRIBUTE"],
    "drop.non.existing.groups.during.sync": ["false"], "groups.path": ["/"]
  }
}
EOF
    }
    GMAP_ID=$(first_id components -r "$R" -q name=groups -q parent="${LDAP_ID}")
    if [ -z "$GMAP_ID" ]; then
      log "creating LDAP group mapper"
      group_mapper_json | "$KC" create components -r "$R" -f -
      GMAP_ID=$(first_id components -r "$R" -q name=groups -q parent="${LDAP_ID}")
    else
      group_mapper_json | "$KC" update "components/${GMAP_ID}" -r "$R" -f -
    fi
  fi

  # Vendor "other" maps firstName from cn (the full name); givenName is the first name in inetOrgPerson.
  if [ "${LDAP_VENDOR:-other}" = other ]; then
    FN_ID=$(first_id components -r "$R" -q name="first name" -q parent="${LDAP_ID}")
    FN_CUR=$([ -n "$FN_ID" ] && "$KC" get "components/${FN_ID}" -r "$R" 2>/dev/null || true)
    if [[ "$FN_CUR" != *'"givenName"'* ]]; then
      log "mapping first name from givenName"
      [ -n "$FN_ID" ] && "$KC" delete "components/${FN_ID}" -r "$R"
      cat <<EOF | "$KC" create components -r "$R" -f -
{
  "name": "first name", "providerId": "user-attribute-ldap-mapper",
  "providerType": "org.keycloak.storage.ldap.mappers.LDAPStorageMapper", "parentId": "${LDAP_ID}",
  "config": { "ldap.attribute": ["givenName"], "user.model.attribute": ["firstName"],
              "read.only": ["$([ "${LDAP_EDIT_MODE:-READ_ONLY}" = WRITABLE ] && echo false || echo true)"],
              "always.read.value.from.ldap": ["true"], "is.mandatory.in.ldap": ["false"] }
}
EOF
    fi
  fi

  log "syncing LDAP"
  [ "$LDAP_GROUPS" = true ] && { "$KC" create "user-storage/${LDAP_ID}/mappers/${GMAP_ID}/sync?direction=fedToKeycloak" -r "$R" >/dev/null || log "WARN group sync failed"; }
  "$KC" create "user-storage/${LDAP_ID}/sync?action=triggerFullSync" -r "$R" >/dev/null || log "WARN user sync failed"
fi

# ---------- clients ----------
# $1 clientId $2 name $3 url $4 type $5 secret
client_json() {
  local id="$1" name="$2" url="$3" type="$4" secret="$5"
  local public=false flow=true sa=false
  case "$type" in
    public) public=true ;;
    confidential) ;;
    service) flow=false; sa=true ;;
    *) log "client ${id}: unknown type '${type}' (public, confidential, service)"; return 1 ;;
  esac
  echo "{"
  echo "  \"clientId\": \"$(jstr "$id")\", \"name\": \"$(jstr "$name")\", \"enabled\": true, \"protocol\": \"openid-connect\","
  echo "  \"publicClient\": ${public}, \"standardFlowEnabled\": ${flow}, \"implicitFlowEnabled\": false,"
  echo "  \"directAccessGrantsEnabled\": false, \"serviceAccountsEnabled\": ${sa},"
  [ "$type" != public ] && echo "  \"clientAuthenticatorType\": \"client-secret\","
  [ "$flow" = true ] && echo "  \"alwaysDisplayInConsole\": true,"
  [ -n "$secret" ] && echo "  \"secret\": \"$(jstr "$secret")\","
  if [ "$flow" = true ]; then
    local u; u=$(jstr "${url%/}")
    echo "  \"rootUrl\": \"${u}\", \"baseUrl\": \"${u}/\", \"redirectUris\": [\"${u}/*\"], \"webOrigins\": [\"${u}\"],"
    echo "  \"attributes\": { \"pkce.code.challenge.method\": \"S256\", \"post.logout.redirect.uris\": \"${u}/*\" }"
  else
    echo "  \"attributes\": {}"
  fi
  echo "}"
}

groups_mapper_json() {
  cat <<EOF
{ "name": "groups", "protocol": "openid-connect", "protocolMapper": "oidc-group-membership-mapper",
  "config": { "full.path": "false", "claim.name": "groups", "id.token.claim": "true", "access.token.claim": "true", "userinfo.token.claim": "true" } }
EOF
}

while IFS='|' read -r cid name url type roles sroles; do
  cid=$(trim "$cid"); name=$(trim "${name:-$cid}"); url=$(trim "${url:-}"); type=$(trim "${type:-public}")
  if [ "$type" != service ] && [ -z "$url" ]; then log "client ${cid}: a base URL is required"; exit 1; fi
  secret=$(secret_for "$cid")
  id=$(first_id clients -r "$R" -q clientId="$cid")
  if [ -z "$id" ]; then
    log "creating client ${cid} (${type})"
    client_json "$cid" "$name" "$url" "$type" "$secret" | "$KC" create clients -r "$R" -f -
    id=$(first_id clients -r "$R" -q clientId="$cid")
  else
    log "updating client ${cid} (${type})"
    client_json "$cid" "$name" "$url" "$type" "$secret" | "$KC" update "clients/${id}" -r "$R" -f -
  fi
  if [ "$type" != service ] && [ -z "$(first_id "clients/${id}/protocol-mappers/models" -r "$R" -q name=groups)" ]; then
    groups_mapper_json | "$KC" create "clients/${id}/protocol-mappers/models" -r "$R" -f - >/dev/null
  fi
  IFS=',' read -ra list <<<"${roles:-}"
  for role in "${list[@]}"; do
    role=$(trim "$role"); [ -z "$role" ] && continue
    "$KC" get "clients/${id}/roles/${role}" -r "$R" >/dev/null 2>&1 || { "$KC" create "clients/${id}/roles" -r "$R" -s name="$role"; log "  role ${cid}:${role}"; }
  done
  IFS=',' read -ra list <<<"${sroles:-}"
  for grant in "${list[@]}"; do
    grant=$(trim "$grant"); [ -z "$grant" ] && continue
    if [ "$type" != service ]; then log "WARN ${cid}: service roles need type service"; continue; fi
    if "$KC" add-roles -r "$R" --uusername "service-account-${cid}" --cclientid "${grant%%:*}" --rolename "${grant#*:}" >/dev/null 2>&1; then
      log "  ${cid} service account: ${grant}"
    else
      log "WARN could not grant ${grant} to ${cid}"
    fi
  done
  # Keycloak 26.8.2 enforces the kc-admin-api audience on the Admin REST API.
  # A service account used for Admin API calls needs this built-in client scope.
  if [ "$type" = service ]; then
    scope=$(client_scope_id kc-admin-api)
    if [ -n "$scope" ]; then
      if "$KC" update "clients/${id}/default-client-scopes/${scope}" -r "$R" -n >/dev/null 2>&1; then
        log "  ${cid}: kc-admin-api scope"
      else
        log "WARN ${cid}: could not assign kc-admin-api scope"
      fi
    fi
  fi
  if [ "$type" != public ] && [ -z "$secret" ]; then
    log "  ${cid}: secret generated by Keycloak (Admin console → Clients → ${cid} → Credentials)"
  fi
done < <(rows "${CONFIG}/clients.conf")

# ---------- groups → client roles ----------
group_id() { first_id groups -r "$R" -q search="$1" -q exact=true; }
while IFS='|' read -r grp grants; do
  grp=$(trim "$grp")
  gid=$(group_id "$grp")
  if [ -z "$gid" ]; then
    if [ "$LDAP_GROUPS" = true ]; then log "WARN group ${grp} is not in LDAP (${LDAP_GROUPS_DN}): skipped"; continue; fi
    log "creating group ${grp}"
    "$KC" create groups -r "$R" -s name="$grp" >/dev/null
  fi
  for grant in ${grants:-}; do
    if "$KC" add-roles -r "$R" --gname "$grp" --cclientid "${grant%%:*}" --rolename "${grant#*:}" >/dev/null 2>&1; then
      log "  ${grp} → ${grant}"
    else
      log "WARN could not grant ${grant} to ${grp}"
    fi
  done
done < <(rows "${CONFIG}/groups.conf")

# ---------- default groups: everyone who signs up (or is created) joins these ----------
IFS=',' read -ra list <<<"${DEFAULT_GROUPS:-}"
for grp in "${list[@]}"; do
  grp=$(trim "$grp"); [ -z "$grp" ] && continue
  gid=$(group_id "$grp")
  if [ -z "$gid" ]; then log "WARN default group ${grp} does not exist (add it to groups.conf)"; continue; fi
  "$KC" update "realms/${R}/default-groups/${gid}" -r "$R" -n >/dev/null
  log "default group ${grp}"
done

# ---------- social login: "Sign in with Google / Microsoft / GitHub" ----------
# IDP_<NAME>_CLIENT_ID and IDP_<NAME>_CLIENT_SECRET come from the provider's developer console; the redirect URI to
# register there is <KEYCLOAK_PUBLIC_URL>/realms/<REALM>/broker/<name>/endpoint. Without a client id it is disabled.
for idp in google microsoft github; do
  up="${idp^^}"; idv="IDP_${up}_CLIENT_ID"; sev="IDP_${up}_CLIENT_SECRET"; id="${!idv:-}"; secret="${!sev:-}"
  exists=false
  if "$KC" get "identity-provider/instances/${idp}" -r "$R" >/dev/null 2>&1; then exists=true; fi
  if [ -z "$id" ]; then
    if [ "$exists" = true ]; then
      "$KC" update "identity-provider/instances/${idp}" -r "$R" -s enabled=false >/dev/null
      log "${idp} sign-in disabled"
    fi
    continue
  fi
  if [ -z "$secret" ]; then log "WARN ${sev} is empty: ${idp} sign-in skipped"; continue; fi
  extra=""
  if [ "$idp" = microsoft ] && [ -n "${IDP_MICROSOFT_TENANT:-}" ]; then extra=", \"tenantId\": \"$(jstr "$IDP_MICROSOFT_TENANT")\""; fi
  json="{ \"alias\": \"${idp}\", \"providerId\": \"${idp}\", \"enabled\": true, \"trustEmail\": true, \"storeToken\": false,
  \"firstBrokerLoginFlowAlias\": \"first broker login\",
  \"config\": { \"clientId\": \"$(jstr "$id")\", \"clientSecret\": \"$(jstr "$secret")\", \"syncMode\": \"IMPORT\"${extra} } }"
  if [ "$exists" = true ]; then
    echo "$json" | "$KC" update "identity-provider/instances/${idp}" -r "$R" -f - >/dev/null
    log "${idp} sign-in updated"
  else
    echo "$json" | "$KC" create identity-provider/instances -r "$R" -f - >/dev/null
    log "${idp} sign-in enabled"
  fi
done

# ---------- local users (development; with LDAP the directory has the people) ----------
if is_true "${SEED_USERS:-false}" && ! is_true "${LDAP_ENABLED:-false}"; then
  while IFS='|' read -r user email first last groups; do
    user=$(trim "$user")
    uid=$(first_id users -r "$R" -q username="$user" -q exact=true)
    if [ -z "$uid" ]; then
      log "creating user ${user}"
      cat <<EOF | "$KC" create users -r "$R" -f - >/dev/null
{ "username": "$(jstr "$user")", "email": "$(jstr "$(trim "${email:-}")")", "firstName": "$(jstr "$(trim "${first:-}")")",
  "lastName": "$(jstr "$(trim "${last:-}")")", "enabled": true, "emailVerified": true }
EOF
      uid=$(first_id users -r "$R" -q username="$user" -q exact=true)
      "$KC" set-password -r "$R" --userid "$uid" --new-password "${SEED_USER_PASSWORD:?SEED_USER_PASSWORD is required with SEED_USERS}" >/dev/null
    fi
    IFS=',' read -ra list <<<"${groups:-}"
    for grp in "${list[@]}"; do
      grp=$(trim "$grp"); [ -z "$grp" ] && continue
      gid=$(group_id "$grp")
      [ -z "$gid" ] && { log "WARN ${user}: no group ${grp}"; continue; }
      "$KC" update "users/${uid}/groups/${gid}" -r "$R" -s realm="$R" -s userId="$uid" -s groupId="$gid" -n >/dev/null
    done
  done < <(rows "${CONFIG}/users.conf")
fi

log "done: ${KEYCLOAK_PUBLIC_URL:-}/realms/${R}/account  (OIDC: ${KEYCLOAK_PUBLIC_URL:-}/realms/${R}/.well-known/openid-configuration)"
