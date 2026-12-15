#!/usr/bin/env bash
set -euo pipefail

: "${AZURE_SUBSCRIPTION_ID:?Missing AZURE_SUBSCRIPTION_ID}"
: "${AZURE_RESOURCE_GROUP:?Missing AZURE_RESOURCE_GROUP}"
: "${PROTOTYPE_DNS_ZONE:?Missing PROTOTYPE_DNS_ZONE}"
: "${DNS_ACTION:?Missing DNS_ACTION}"

zone="$PROTOTYPE_DNS_ZONE"
if [[ ! "$zone" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ || ${#zone} -gt 200 ]]; then
  echo "PROTOTYPE_DNS_ZONE must be a lowercase DNS zone name." >&2
  exit 1
fi
case "$DNS_ACTION" in setup|check|check-cleanup|bind|cleanup) ;; *) echo "Invalid DNS_ACTION." >&2; exit 1 ;; esac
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
zone_id="$group/providers/Microsoft.Network/dnsZones/$zone"
zone_url="https://management.azure.com$zone_id?api-version=2018-05-01"
zones="$(az network dns zone list --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
count="$(jq -er --arg zone "$zone" '
  if type == "array" then [.[] | select((.name | ascii_downcase) == $zone)] | length
  else error("Invalid DNS zone listing") end' <<< "$zones")"
if [[ "$count" == 0 ]]; then
  if [[ "$DNS_ACTION" != setup ]]; then
    echo "The configured DNS zone is missing; run DNS setup first." >&2
    exit 1
  fi
  # A previous zone may have been deleted while its parent delegation remains.
  parent="${zone#*.}"
  parent_servers="$(dig +time=3 +tries=2 +short NS "$parent")"
  if [[ -z "$parent_servers" ]]; then
    echo "Could not resolve authoritative nameservers for $parent." >&2
    exit 1
  fi
  while IFS= read -r nameserver; do
    [[ "$nameserver" =~ ^[A-Za-z0-9.-]+$ ]] || { echo "Invalid parent nameserver." >&2; exit 1; }
    answer="$(dig +time=3 +tries=2 +norecurse @"$nameserver" NS "$zone")"
    if ! grep -Eq 'status: (NOERROR|NXDOMAIN),' <<< "$answer"; then
      echo "Could not verify delegation at parent nameserver $nameserver." >&2
      exit 1
    fi
    if awk -v zone="$zone." 'tolower($1) == zone && toupper($4) == "NS" {found=1} END {exit !found}' <<< "$answer"; then
      echo "$zone is already delegated; refusing to create a replacement zone." >&2
      exit 1
    fi
  done <<< "$parent_servers"
  az rest --method put --url "$zone_url" --headers 'If-None-Match=*' \
    --body '{"location":"global","tags":{"application":"pd-mortgages-demo","managedBy":"prototype-dns","pd-owner":"mortgage-prototype"}}' --output none
elif [[ "$count" != 1 ]]; then
  echo "DNS zone listing is ambiguous." >&2
  exit 1
fi
zone_state="$(az network dns zone show --resource-group "$AZURE_RESOURCE_GROUP" --name "$zone" --output json)"
if ! jq -e --arg id "$zone_id" '
  (.id | type == "string" and ascii_downcase == ($id | ascii_downcase)) and
  .tags.application == "pd-mortgages-demo" and .tags.managedBy == "prototype-dns" and
  .tags["pd-owner"] == "mortgage-prototype" and
  (.nameServers | type == "array" and length >= 2 and
    all(.[]; type == "string" and test("^[A-Za-z0-9.-]+$")))
' <<< "$zone_state" >/dev/null; then
  echo "DNS zone ownership, scope or nameservers could not be verified." >&2
  exit 1
fi
if [[ "$DNS_ACTION" == setup ]]; then
  echo "Delegate $zone to these Azure DNS nameservers:"
  jq -r '.nameServers[]' <<< "$zone_state"
  exit 0
fi

# Accept only records created by this workflow whose values still match their
# ownership metadata; this prevents adoption or deletion of edited records.
records="$(az network dns record-set list --resource-group "$AZURE_RESOURCE_GROUP" --zone-name "$zone" --output json)"
if ! jq -e --arg zone_id "$zone_id" '
  def expected:
    if .name == "staff" and (.type | ascii_downcase) == "microsoft.network/dnszones/cname" then "staff-web"
    elif .name == "apply" and (.type | ascii_downcase) == "microsoft.network/dnszones/cname" then "mortgages-web"
    elif .name == "asuid.staff" and (.type | ascii_downcase) == "microsoft.network/dnszones/txt" then "staff-web"
    elif .name == "asuid.apply" and (.type | ascii_downcase) == "microsoft.network/dnszones/txt" then "mortgages-web"
    else null end;
  type == "array" and
  ([.[] | select(.name == "@" and (.type | ascii_downcase) == "microsoft.network/dnszones/ns")] | length == 1) and
  ([.[] | select(.name == "@" and (.type | ascii_downcase) == "microsoft.network/dnszones/soa")] | length == 1) and
  (group_by([.type, .name]) | all(.[]; length == 1)) and
  all(.[];
    (.type | ascii_downcase) as $type |
    if .name == "@" and ($type == "microsoft.network/dnszones/ns" or $type == "microsoft.network/dnszones/soa") then true
    else
      expected as $target | .name as $name | $target != null and
      (.id | type == "string" and ascii_downcase == (($zone_id + "/" + ($type | split("/") | last) + "/" + $name) | ascii_downcase)) and
      (.etag | type == "string" and length > 0) and
      .metadata["pd-owner"] == "mortgage-prototype" and .metadata["pd-target"] == $target and
      (.metadata["pd-value"] | type == "string" and length > 0) and
      (if ($type | endswith("/cname")) then
        .cnameRecord.cname == .metadata["pd-value"]
       else
        [.txtRecords[]?.value[]?] == [.metadata["pd-value"]]
       end)
    end)
' <<< "$records" >/dev/null; then
  echo "DNS records are unexpected, unowned or changed; no DNS records were changed." >&2
  exit 1
fi

if [[ "$DNS_ACTION" == check-cleanup ]]; then
  echo "Public DNS records are safe to remove."
  exit 0
fi
if [[ "$DNS_ACTION" == cleanup ]]; then
  while IFS= read -r record; do
    id="$(jq -er '.id' <<< "$record")"
    etag="$(jq -er '.etag' <<< "$record")"
    az rest --method delete --url "https://management.azure.com$id?api-version=2018-05-01" \
      --headers "If-Match=$etag" --output none
  done < <(jq -c '.[] | select(.name != "@")' <<< "$records")
  remaining="$(az network dns record-set list --resource-group "$AZURE_RESOURCE_GROUP" --zone-name "$zone" --output json)"
  if ! jq -e 'type == "array" and length == 2 and
    ([.[] | select(.name == "@" and (.type | ascii_downcase) == "microsoft.network/dnszones/ns")] | length == 1) and
    ([.[] | select(.name == "@" and (.type | ascii_downcase) == "microsoft.network/dnszones/soa")] | length == 1)
  ' <<< "$remaining" >/dev/null; then
    echo "Public DNS records remain after cleanup; inspect them before retrying." >&2
    exit 1
  fi
  echo "Removed owned application DNS records; the DNS zone remains."
  exit 0
fi

expected_ns="$(jq -r '.nameServers[] | ascii_downcase | rtrimstr(".")' <<< "$zone_state" | LC_ALL=C sort -u)"
actual_ns="$(dig +short NS "$zone" | tr '[:upper:]' '[:lower:]' | sed 's/\.$//' | LC_ALL=C sort -u)"
if [[ -z "$actual_ns" || "$actual_ns" != "$expected_ns" ]]; then
  echo "Public DNS does not yet delegate $zone to the assigned Azure nameservers." >&2
  exit 1
fi
if [[ "$DNS_ACTION" == check ]]; then
  echo "DNS zone ownership and public delegation verified."
  exit 0
fi

# Read and verify both apps before writing either record.
environment_id="$group/providers/Microsoft.App/managedEnvironments/mortgage-demo-env"
environment="$(az containerapp env show --resource-group "$AZURE_RESOURCE_GROUP" --name mortgage-demo-env --output json)"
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
  state="$(az containerapp show --resource-group "$AZURE_RESOURCE_GROUP" --name "$app" --output json)"
  if ! jq -e --arg id "$group/providers/Microsoft.App/containerApps/$app" --arg environment "$environment_id" \
    --arg app "$app" --arg domain "$default_domain" '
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
    --arg prefix "$group/providers/Microsoft.App/managedEnvironments/mortgage-demo-env/managedCertificates/" '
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
  for kind in CNAME TXT; do
    if [[ "$kind" == CNAME ]]; then
      name="$label"
      value="$(jq -er --arg app "$app" '.[$app].properties.configuration.ingress.fqdn' <<< "$apps")"
    else
      name="asuid.$label"
      value="$(jq -er --arg app "$app" '.[$app].properties.customDomainVerificationId' <<< "$apps")"
    fi
    existing="$(jq -c --arg name "$name" --arg kind "$kind" \
      '[.[] | select(.name == $name and (.type | ascii_downcase | endswith("/" + ($kind | ascii_downcase))))] | .[0] // null' <<< "$records")"
    if [[ "$existing" != null ]] && [[ "$(jq -r '.metadata["pd-value"]' <<< "$existing")" == "$value" ]]; then
      continue
    fi
    body="$(jq -cn --arg app "$app" --arg value "$value" --arg kind "$kind" '
      {properties:({TTL:300, metadata:{"pd-owner":"mortgage-prototype","pd-target":$app,"pd-value":$value}} +
        if $kind == "CNAME" then {CNAMERecord:{cname:$value}} else {TXTRecords:[{value:[$value]}]} end)}')"
    header='If-None-Match=*'
    if [[ "$existing" != null ]]; then header="If-Match=$(jq -er '.etag' <<< "$existing")"; fi
    az rest --method put --url "https://management.azure.com$zone_id/$kind/$name?api-version=2018-05-01" \
      --headers "$header" --body "$body" --output none
  done
  hostname="$label.$zone"
  binding="$(jq -c --arg app "$app" --arg host "$hostname" '
    [.[$app].properties.configuration.ingress.customDomains[]? | select(.name == $host)] | .[0] // null
  ' <<< "$apps")"
  if [[ "$binding" == null ]]; then
    az containerapp hostname add --name "$app" --resource-group "$AZURE_RESOURCE_GROUP" \
      --hostname "$hostname" --output none
  fi
  if ! jq -e '.bindingType == "SniEnabled" and (.certificateId | type == "string" and length > 0)' <<< "$binding" >/dev/null; then
    certificates="$(az containerapp env certificate list --name mortgage-demo-env \
      --resource-group "$AZURE_RESOURCE_GROUP" --managed-certificates-only --output json)"
    matching="$(jq -c --arg host "$hostname" --arg label "$label" --arg prefix "$environment_id/managedCertificates/" '
      if type != "array" then error("Invalid managed certificate list") else
        [.[] | select((.properties.subjectName // "" | ascii_downcase | ltrimstr("cn=")) == ($host | ascii_downcase))] |
        if length > 1 or any(.[];
          (.name | type != "string" or (test("^pd-" + $label + "-[0-9a-f]{20}$") | not)) or
          (.id | type != "string" or (ascii_downcase | startswith($prefix | ascii_downcase) | not)))
        then error("Conflicting managed certificate")
        else .[0] // null end
      end
    ' <<< "$certificates")"
    if [[ "$matching" == null ]]; then
      cert_name="pd-$label-$(openssl rand -hex 10)"
      az containerapp env certificate create --name mortgage-demo-env --resource-group "$AZURE_RESOURCE_GROUP" \
        --certificate-name "$cert_name" --hostname "$hostname" --validation-method CNAME --output none
    else
      cert_name="$(jq -er '.name' <<< "$matching")"
    fi
    cert_id="$environment_id/managedCertificates/$cert_name"
    ready=false
    for ((attempt=1; attempt<=40; attempt++)); do
      certificates="$(az containerapp env certificate list --name mortgage-demo-env \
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
    az containerapp hostname bind --name "$app" --resource-group "$AZURE_RESOURCE_GROUP" \
      --hostname "$hostname" --environment mortgage-demo-env --certificate "$cert_id" --output none
  fi
  bound="$(az containerapp show --resource-group "$AZURE_RESOURCE_GROUP" --name "$app" --output json)"
  if ! jq -e --arg host "$hostname" \
    --arg prefix "$group/providers/Microsoft.App/managedEnvironments/mortgage-demo-env/managedCertificates/" '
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
