#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/services.sh"

: "${AZURE_SUBSCRIPTION_ID:?Missing AZURE_SUBSCRIPTION_ID}"
: "${AZURE_RESOURCE_GROUP:?Missing AZURE_RESOURCE_GROUP}"
: "${PROTOTYPE_DNS_ZONE:?Missing PROTOTYPE_DNS_ZONE}"
: "${DNS_ACTION:?Missing DNS_ACTION}"

zone="$PROTOTYPE_DNS_ZONE"
if [[ ! "$zone" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ || ${#zone} -gt 200 ]]; then
  echo "PROTOTYPE_DNS_ZONE must be a lowercase DNS zone name." >&2
  exit 1
fi
case "$DNS_ACTION" in setup|check|check-cleanup|staff-target|bind|cleanup) ;; *) echo "Invalid DNS_ACTION." >&2; exit 1 ;; esac
if [[ "$(az account show --query id --output tsv)" != "$AZURE_SUBSCRIPTION_ID" ]]; then
  echo "Selected Azure subscription does not match the configured subscription." >&2
  exit 1
fi
group="$(az group show --name "$AZURE_RESOURCE_GROUP" --query id --output tsv)"
expected_group="/subscriptions/$AZURE_SUBSCRIPTION_ID/resourceGroups/$AZURE_RESOURCE_GROUP"
if ! jq -en --arg actual "$group" --arg expected "$expected_group" \
  '($actual | ascii_downcase) == ($expected | ascii_downcase)' >/dev/null; then
  echo "Resource group does not match the configured subscription." >&2
  exit 1
fi
dns_helper="$(dirname "$0")/cloudflare_dns.py"
case "$DNS_ACTION" in
  setup|check)
    python3 "$dns_helper" check
    echo "Cloudflare zone and public delegation verified."
    exit 0 ;;
  check-cleanup|staff-target|cleanup)
    python3 "$dns_helper" "$DNS_ACTION"
    exit 0 ;;
esac
python3 "$dns_helper" check

# Read and verify both apps before writing either record.
environment_name="$(service_environment_name staff-web)"
environment_id="$group/providers/Microsoft.App/managedEnvironments/$environment_name"
environment="$(az containerapp env show --resource-group "$AZURE_RESOURCE_GROUP" --name "$environment_name" --output json)"
if ! jq -e --arg id "$environment_id" '
  (.id | type == "string" and ascii_downcase == ($id | ascii_downcase)) and
  (.properties.defaultDomain | type == "string" and
    (ascii_downcase | test("^[a-z0-9][a-z0-9-]*(\\.[a-z0-9][a-z0-9-]*)*\\.azurecontainerapps\\.io$")))
' <<< "$environment" >/dev/null; then
  echo "Could not verify the Container Apps environment and its generated domain." >&2
  exit 1
fi
default_domain="$(jq -er '.properties.defaultDomain | ascii_downcase' <<< "$environment")"
apps='{}'
for app in staff-web mortgages-web; do
  app_name="$(service_app_name "$app")"
  state="$(az containerapp show --resource-group "$AZURE_RESOURCE_GROUP" --name "$app_name" --output json)"
  if ! jq -e --arg id "$group/providers/Microsoft.App/containerApps/$app_name" --arg environment "$environment_id" \
    --arg app "$app_name" --arg domain "$default_domain" '
    (.id | type == "string" and ascii_downcase == ($id | ascii_downcase)) and
    .tags.application == "pd-mortgages-demo" and .tags.managedBy == "bicep" and
    ((.properties.environmentId // .properties.managedEnvironmentId) |
      type == "string" and ascii_downcase == ($environment | ascii_downcase)) and
    (.properties.environmentId == null or (.properties.environmentId | ascii_downcase) == ($environment | ascii_downcase)) and
    (.properties.managedEnvironmentId == null or (.properties.managedEnvironmentId | ascii_downcase) == ($environment | ascii_downcase)) and
    .properties.configuration.ingress.external == true and
    (.properties.configuration.ingress.fqdn |
      type == "string" and ascii_downcase == (($app + "." + $domain) | ascii_downcase)) and
    (.properties.customDomainVerificationId | type == "string" and test("^[A-Za-z0-9]+$"))
  ' <<< "$state" >/dev/null; then
    echo "Could not verify owned public app $app and its domain settings." >&2
    exit 1
  fi
  apps="$(jq -cn --argjson apps "$apps" --arg app "$app" --argjson state "$state" '$apps + {($app):$state}')"
done
for entry in 'staff staff-web' 'apply mortgages-web'; do
  read -r label app <<< "$entry"
  if ! jq -e --arg app "$app" --arg host "$label.$zone" \
    --arg prefix "$environment_id/managedCertificates/" '
    (.[$app].properties.configuration.ingress.customDomains // []) |
    type == "array" and ([.[] | select(.name == $host)] |
      length <= 1 and all(.[];
        .bindingType == "Disabled" or
        (.bindingType == "SniEnabled" and
          (.certificateId | type == "string" and (ascii_downcase | startswith($prefix | ascii_downcase))))))
  ' <<< "$apps" >/dev/null; then
    echo "The existing custom-domain bindings for $app are invalid." >&2
    exit 1
  fi
done

for entry in 'staff staff-web' 'apply mortgages-web'; do
  read -r label app <<< "$entry"
  app_name="$(service_app_name "$app")"
  for kind in CNAME TXT; do
    if [[ "$kind" == CNAME ]]; then
      name="$label"
      value="$(jq -er --arg app "$app" '.[$app].properties.configuration.ingress.fqdn' <<< "$apps")"
    else
      name="asuid.$label"
      value="$(jq -er --arg app "$app" '.[$app].properties.customDomainVerificationId' <<< "$apps")"
    fi
    python3 "$dns_helper" put "$name" "$kind" "$value"
  done
  hostname="$label.$zone"
  expected_cname="$(jq -er --arg app "$app" '.[$app].properties.configuration.ingress.fqdn | ascii_downcase' <<< "$apps")"
  expected_txt="$(jq -er --arg app "$app" '.[$app].properties.customDomainVerificationId' <<< "$apps")"
  resolved=false
  for ((attempt=1; attempt<=121; attempt++)); do
    cname=''
    txt=''
    if ! cname="$(dig +time=3 +tries=2 +short CNAME "$hostname")"; then
      echo "DNS lookup failed for $hostname; retrying." >&2
    fi
    if ! txt="$(dig +time=3 +tries=2 +short TXT "asuid.$hostname")"; then
      echo "DNS verification lookup failed for $hostname; retrying." >&2
    fi
    cname="$(printf '%s' "$cname" | tr '[:upper:]' '[:lower:]' | sed 's/\.$//')"
    txt="${txt#\"}"
    txt="${txt%\"}"
    if [[ "$cname" == "$expected_cname" && "$txt" == "$expected_txt" ]]; then
      resolved=true
      break
    fi
    if (( attempt < 121 )); then sleep 15; fi
  done
  if [[ "$resolved" != true ]]; then
    echo "DNS records for $hostname have not propagated; inspect DNS before retrying." >&2
    exit 1
  fi
  binding="$(jq -c --arg app "$app" --arg host "$hostname" '
    [.[$app].properties.configuration.ingress.customDomains[]? | select(.name == $host)] | .[0] // null
  ' <<< "$apps")"
  if [[ "$binding" == null ]]; then
    az containerapp hostname add --name "$app_name" --resource-group "$AZURE_RESOURCE_GROUP" \
      --hostname "$hostname" --output none
  fi
  if ! jq -e '.bindingType == "SniEnabled" and (.certificateId | type == "string" and length > 0)' <<< "$binding" >/dev/null; then
    certificates="$(az containerapp env certificate list --name "$environment_name" \
      --resource-group "$AZURE_RESOURCE_GROUP" --managed-certificates-only --output json)"
    matching="$(jq -c --arg host "$hostname" --arg label "$label" --arg prefix "$environment_id/managedCertificates/" '
      if type != "array" then error("Invalid managed certificate list") else
        [.[] | select((.properties.subjectName // "" | ascii_downcase | ltrimstr("cn=")) == ($host | ascii_downcase))] |
        if length > 1 or any(.[];
          (.name | type != "string" or (test("^(pd-" + $label + "|cert-pd-mortgage-" + $label + ")-[0-9a-f]{20}$") | not)) or
          (.id | type != "string" or (ascii_downcase | startswith($prefix | ascii_downcase) | not)))
        then error("Conflicting managed certificate")
        else .[0] // null end
      end
    ' <<< "$certificates")"
    if [[ "$matching" == null ]]; then
      cert_name="cert-pd-mortgage-$label-$(openssl rand -hex 10)"
      az containerapp env certificate create --name "$environment_name" --resource-group "$AZURE_RESOURCE_GROUP" \
        --certificate-name "$cert_name" --hostname "$hostname" --validation-method CNAME --output none
    else
      cert_name="$(jq -er '.name' <<< "$matching")"
    fi
    cert_id="$environment_id/managedCertificates/$cert_name"
    ready=false
    for ((attempt=1; attempt<=40; attempt++)); do
      certificates="$(az containerapp env certificate list --name "$environment_name" \
        --resource-group "$AZURE_RESOURCE_GROUP" --managed-certificates-only --output json)"
      status="$(jq -er --arg name "$cert_name" --arg host "$hostname" --arg id "$cert_id" '
        if type != "array" then error("Invalid managed certificate list") else . end |
        [.[] | select(.name == $name)] |
        if length == 0 then "NotVisible"
        elif length != 1 then error("Managed certificate is ambiguous")
        elif (.[0].id | ascii_downcase) != ($id | ascii_downcase) or
          (.[0].properties.subjectName | ascii_downcase | ltrimstr("cn=")) != ($host | ascii_downcase)
        then error("Managed certificate identity mismatch")
        else .[0].properties.provisioningState | select(type == "string" and length > 0) end
      ' <<< "$certificates")"
      if [[ "$status" == Succeeded ]]; then ready=true; break; fi
      if [[ "$status" == Failed || "$status" == Canceled ]]; then
        echo "Managed certificate $cert_name failed ($status); inspect it before retrying." >&2
        exit 1
      fi
      sleep 30
    done
    if [[ "$ready" != true ]]; then
      echo "Managed certificate $cert_name is not ready; inspect it before retrying." >&2
      exit 1
    fi
    az containerapp hostname bind --name "$app_name" --resource-group "$AZURE_RESOURCE_GROUP" \
      --hostname "$hostname" --environment "$environment_name" --certificate "$cert_id" --output none
  fi
  bound="$(az containerapp show --resource-group "$AZURE_RESOURCE_GROUP" --name "$app_name" --output json)"
  if ! jq -e --arg host "$hostname" \
    --arg prefix "$environment_id/managedCertificates/" '
    [.properties.configuration.ingress.customDomains[]? |
      select(.name == $host and .bindingType == "SniEnabled" and
        (.certificateId | type == "string" and (ascii_downcase | startswith($prefix | ascii_downcase))))] | length == 1
  ' <<< "$bound" >/dev/null; then
    echo "The TLS binding for $hostname could not be verified." >&2
    exit 1
  fi
  if ! curl --silent --show-error --fail --max-time 10 --retry 12 --retry-delay 10 \
    --retry-all-errors "https://$hostname/health/ready" >/dev/null; then
    echo "HTTPS readiness failed for $hostname; inspect DNS, certificate and app health before retrying." >&2
    exit 1
  fi
done
echo "Customer: https://apply.$zone"
echo "Staff: https://staff.$zone"
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  printf '## Custom domains\n\n- Customer: https://apply.%s\n- Staff: https://staff.%s\n' "$zone" "$zone" >> "$GITHUB_STEP_SUMMARY"
fi
