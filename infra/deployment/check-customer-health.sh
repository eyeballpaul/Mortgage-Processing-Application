#!/usr/bin/env bash
set -euo pipefail
set +x
source "$(dirname "$0")/services.sh"

reported=false
report() {
  local message="$1"
  if [[ "$message" == Failed:* ]]; then
    message="$message Deployment changes were not rolled back."
  fi
  reported=true
  echo "$message"
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    printf '## Customer deep health check\n\n%s\n' "$message" >> "$GITHUB_STEP_SUMMARY"
  fi
}
report_unexpected_failure() {
  local status=$?
  if (( status != 0 )) && [[ "$reported" == false ]]; then
    report "Failed: the customer deep health check could not run." >&2
  fi
}
trap report_unexpected_failure EXIT

if [[ -z "${OPERATOR_HEALTH_KEY:-}" ]]; then
  report "Skipped: OPERATOR_HEALTH_KEY is not configured."
  exit 0
fi
if [[ ! "$OPERATOR_HEALTH_KEY" =~ ^[0-9a-fA-F]{64}$ ]]; then
  report "Failed: OPERATOR_HEALTH_KEY must contain 64 hexadecimal characters."
  exit 1
fi
: "${AZURE_SUBSCRIPTION_ID:?Missing AZURE_SUBSCRIPTION_ID}"
: "${AZURE_RESOURCE_GROUP:?Missing AZURE_RESOURCE_GROUP}"

subscription="$(az account show --query id --output tsv)"
if [[ "$subscription" != "$AZURE_SUBSCRIPTION_ID" ]]; then
  report "Failed: the selected Azure subscription does not match the deployment."
  exit 1
fi
app_name="$(service_app_name mortgages-web)"
environment_name="$(service_environment_name mortgages-web)"
app="$(az containerapp show --resource-group "$AZURE_RESOURCE_GROUP" --name "$app_name" \
  --query '{id:id,environmentId:properties.environmentId,external:properties.configuration.ingress.external,fqdn:properties.configuration.ingress.fqdn}' --output json)"
environment="$(az containerapp env show --resource-group "$AZURE_RESOURCE_GROUP" --name "$environment_name" \
  --query '{id:id,defaultDomain:properties.defaultDomain}' --output json)"
group_id="/subscriptions/$AZURE_SUBSCRIPTION_ID/resourceGroups/$AZURE_RESOURCE_GROUP"
app_id="$group_id/providers/Microsoft.App/containerApps/$app_name"
environment_id="$group_id/providers/Microsoft.App/managedEnvironments/$environment_name"

# Only send the key to the Azure-generated hostname of the expected public app.
if ! jq -en --argjson app "$app" --argjson env "$environment" \
  --arg app_id "$app_id" --arg environment_id "$environment_id" --arg app_name "$app_name" '
  ($env.defaultDomain // "" | ascii_downcase) as $domain |
  ($app.fqdn // "" | ascii_downcase) as $host |
  ($app.id | ascii_downcase) == ($app_id | ascii_downcase) and
  ($env.id | ascii_downcase) == ($environment_id | ascii_downcase) and
  ($app.environmentId | ascii_downcase) == ($environment_id | ascii_downcase) and
  $app.external == true and
  ($domain | test("^[a-z0-9][a-z0-9-]*(\\.[a-z0-9][a-z0-9-]*)*\\.azurecontainerapps\\.io$")) and
  $host == ($app_name + "." + $domain)
' >/dev/null; then
  report "Failed: the customer app or its Azure-generated hostname could not be verified."
  exit 1
fi
hostname="$(jq -er '.fqdn' <<< "$app")"

# Limit both the overall warm-up and each HTTP request; never retry a write.
SECONDS=0
for ((attempt=1; attempt<=16; attempt++)); do
  remaining=$((240 - SECONDS))
  if (( remaining <= 0 )); then break; fi
  request_timeout="$remaining"
  if (( request_timeout > 100 )); then request_timeout=100; fi
  if status="$(printf 'header = "X-Operator-Key: %s"\nurl = "https://%s/health/deep"\n' \
    "$OPERATOR_HEALTH_KEY" "$hostname" |
    curl --disable --config - --silent --show-error --connect-timeout 10 \
      --max-time "$request_timeout" --output /dev/null --write-out '%{http_code}')"; then
    case "$status" in
      200)
        report "Passed: customer deep health check returned HTTP 200."
        exit 0 ;;
      429|500|502|503|504)
        echo "Deep health check attempt $attempt returned HTTP $status; retrying while dependencies start." ;;
      *)
        report "Failed: customer deep health check returned HTTP $status; verify the key and endpoint."
        exit 1 ;;
    esac
  else
    echo "Deep health check attempt $attempt encountered a network error or timeout; retrying." >&2
  fi
  remaining=$((240 - SECONDS))
  if (( attempt == 16 || remaining <= 0 )); then break; fi
  if (( remaining < 15 )); then sleep "$remaining"; else sleep 15; fi
done

report "Failed: customer deep health check did not become healthy within the retry limit."
exit 1
