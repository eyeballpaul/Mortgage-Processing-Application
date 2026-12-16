#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail

# Add or remove the deployed Staff Web OIDC callback URLs in its Entra registration.
# Preserves other unindexed redirect URIs and rejects indexed redirect settings.
# Fail fast when required configuration is unavailable for staff application callback synchronization.
: "${AZURE_RESOURCE_GROUP:?Missing AZURE_RESOURCE_GROUP}"
# Fail fast when required configuration is unavailable for staff application callback synchronization.
: "${STAFF_CLIENT_ID:?Missing STAFF_CLIENT_ID}"
# Capture the validated action for subsequent staff application callback synchronization steps.
action="${STAFF_CALLBACK_ACTION:-add}"
# Gate staff application callback synchronization on the prerequisite expressed in this condition.
if [[ "$action" != add && "$action" != remove ]]; then
  # Provide the operator with status or guidance for staff application callback synchronization.
  echo "Invalid staff callback action." >&2
  # Stop staff application callback synchronization when the current validation or operation cannot safely continue.
  exit 1
fi

# Tie callback changes to the expected deployed app and client registration.
# Capture the live application or job definition being checked before deployment for subsequent staff application callback synchronization steps.
source "$(dirname "$0")/services.sh"
app="$(az containerapp show --name "$(service_app_name staff-web)" --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
# Gate staff application callback synchronization on the prerequisite expressed in this condition.
if ! jq -e --arg client "$STAFF_CLIENT_ID" '
  any(.properties.template.containers[0].env[]?; .name == "AzureAd__ClientId" and .value == $client)
' <<< "$app" >/dev/null; then
  # Provide the operator with status or guidance for staff application callback synchronization.
  echo "The deployed staff app does not match STAFF_CLIENT_ID." >&2
  # Stop staff application callback synchronization when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the validated hostname for subsequent staff application callback synchronization steps.
hostname="$(jq -er '.properties.configuration.ingress.fqdn | select(type == "string" and length > 0)' <<< "$app")"
# Gate staff application callback synchronization on the prerequisite expressed in this condition.
if [[ ! "$hostname" =~ ^[A-Za-z0-9][A-Za-z0-9.-]*$ ]]; then
  # Provide the operator with status or guidance for staff application callback synchronization.
  echo "The staff app returned an invalid hostname." >&2
  # Stop staff application callback synchronization when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the validated signin for subsequent staff application callback synchronization steps.
signin="https://$hostname/signin-oidc"
# Capture the validated signout for subsequent staff application callback synchronization steps.
signout="https://$hostname/signout-callback-oidc"
callbacks="$(jq -cn --arg signin "$signin" --arg signout "$signout" '[$signin, $signout]')"
if [[ -n "${PROTOTYPE_DNS_ZONE:-}" ]]; then
  if [[ ! "$PROTOTYPE_DNS_ZONE" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]]; then
    echo "Invalid public DNS zone." >&2
    exit 1
  fi
  custom_host="staff.$PROTOTYPE_DNS_ZONE"
  if [[ "$action" == add ]] && ! jq -e --arg host "$custom_host" '
    any(.properties.configuration.ingress.customDomains[]?;
      .name == $host and .bindingType == "SniEnabled" and (.certificateId | type == "string" and length > 0))
  ' <<< "$app" >/dev/null; then
    echo "The custom staff hostname does not have a verified TLS binding." >&2
    exit 1
  fi
  callbacks="$(jq -c --arg host "$custom_host" \
    '. + ["https://" + $host + "/signin-oidc", "https://" + $host + "/signout-callback-oidc"]' <<< "$callbacks")"
fi
# Capture the validated registration for subsequent staff application callback synchronization steps.
registration="$(az ad app show --id "$STAFF_CLIENT_ID" --output json)"
# Capture the validated object id for subsequent staff application callback synchronization steps.
object_id="$(jq -er '.id | select(type == "string" and length > 0)' <<< "$registration")"
# Prepare the smallest Graph patch while preserving unrelated registration settings.
# Capture the validated update for subsequent staff application callback synchronization steps.
update="$(jq -ce --argjson callbacks "$callbacks" --arg action "$action" '
  (.web.redirectUris // []) as $uris |
  if ($uris | type == "array" and all(.[]; type == "string")) and
    ((.web.redirectUriSettings // []) | type == "array" and all(.[]; .index == null)) then
    {web: (((.web // {}) | del(.redirectUriSettings)) + {redirectUris:
      (if $action == "add" then $uris + $callbacks | unique
       else $uris | map(. as $uri | select(($callbacks | index($uri)) == null)) end)})}
  else error("Invalid or indexed staff redirect settings") end
' <<< "$registration")"
# Avoid a write when both callbacks already have the requested state.
if ! jq -e --argjson callbacks "$callbacks" --arg action "$action" '
  (.web.redirectUris // []) as $uris |
  all($callbacks[]; . as $callback |
    if $action == "add" then ($uris | index($callback)) != null
    else ($uris | index($callback)) == null end)
' <<< "$registration" >/dev/null; then
  # Use the Azure or GitHub result required by staff callback synchronization.
  az rest --method patch --url "https://graph.microsoft.com/v1.0/applications/$object_id" \
    --body "$update" --output none
  # Read back the registration until Graph confirms the exact requested state.
  verified=false
  # Apply the staff callback synchronization step to each item in this declared set.
  for ((attempt=1; attempt<=6; attempt++)); do
    # Record state needed by subsequent steps in staff callback synchronization.
    after="$(az ad app show --id "$STAFF_CLIENT_ID" --output json)"
    # Gate staff callback synchronization on the prerequisite being checked here.
    if jq -e --argjson before "$registration" --argjson callbacks "$callbacks" --arg action "$action" '
      .web as $web | (.web.redirectUris // []) as $uris |
      all($callbacks[]; . as $callback |
        if $action == "add" then ($uris | index($callback)) != null
        else ($uris | index($callback)) == null end) and
      all(($before.web.redirectUris // [])[] | . as $uri | select($action == "add" or ($callbacks | index($uri)) == null);
        . as $old | ($uris | index($old)) != null) and
      all((($before.web // {}) | to_entries[] | select(.key != "redirectUris" and .key != "redirectUriSettings"));
        . as $entry | $web[$entry.key] == $entry.value)
    ' <<< "$after" >/dev/null; then
      # Record state needed by subsequent steps in staff callback synchronization.
      verified=true
      # Perform the next required step in staff callback synchronization.
      break
    fi
    # Perform the next required step in staff callback synchronization.
    sleep 5
  done
  # Gate staff callback synchronization on the prerequisite being checked here.
  if [[ "$verified" != true ]]; then
    # Provide the operator with status or guidance for staff callback synchronization.
    echo "Staff callback update could not be verified; inspect the app registration." >&2
    # Stop staff callback synchronization when the current validation or operation cannot safely continue.
    exit 1
  fi
fi
