#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail

# Delete recognized prototype resources while retaining the group, identities, AI account and optional vault.
# This deliberately refuses unknown resources and verifies ownership before deleting data.
# Fail fast when required configuration is unavailable for guarded prototype cleanup workflow.
: "${AZURE_SUBSCRIPTION_ID:?Missing AZURE_SUBSCRIPTION_ID}"
# Fail fast when required configuration is unavailable for guarded prototype cleanup workflow.
: "${AZURE_RESOURCE_GROUP:?Missing AZURE_RESOURCE_GROUP}"
# Fail fast when required configuration is unavailable for guarded prototype cleanup workflow.
: "${AZURE_CONTAINER_REGISTRY:?Missing AZURE_CONTAINER_REGISTRY}"
# Fail fast when required configuration is unavailable for guarded prototype cleanup workflow.
: "${AZURE_SQL_SERVER:?Missing AZURE_SQL_SERVER}"
# Fail fast when required configuration is unavailable for guarded prototype cleanup workflow.
: "${AZURE_STORAGE_ACCOUNT:?Missing AZURE_STORAGE_ACCOUNT}"
# Fail fast when required configuration is unavailable for guarded prototype cleanup workflow.
: "${STAFF_CLIENT_ID:?Missing STAFF_CLIENT_ID}"

# A failed cleanup can leave billable resources; make that explicit to the caller.
# Define a reusable operation for guarded prototype cleanup workflow.
cleanup_failure() {
  # Capture the exit status of the operation being handled for subsequent guarded prototype cleanup workflow steps.
  local status=$?
  # Gate guarded prototype cleanup workflow on the prerequisite expressed in this condition.
  if [[ "$status" != 0 ]]; then
    # Provide the operator with status or guidance for guarded prototype cleanup workflow.
    echo "Cleanup failed or stopped. Some billable resources may remain; review the error and retry after correcting it." >&2
  fi
}
# Coordinate a required shell operation in guarded prototype cleanup workflow.
trap cleanup_failure EXIT

# Confirm the selected subscription and exact resource-group scope before discovery.
# Capture the validated subscription for subsequent guarded prototype cleanup workflow steps.
subscription="$(az account show --query id --output tsv)"
# Confirm Azure CLI is using the subscription configured for this deployment.
if [[ "$subscription" != "$AZURE_SUBSCRIPTION_ID" ]]; then
  # Provide the operator with status or guidance for guarded prototype cleanup workflow.
  echo "The selected subscription does not match AZURE_SUBSCRIPTION_ID." >&2
  # Stop guarded prototype cleanup workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Gate guarded prototype cleanup workflow on the prerequisite expressed in this condition.
if [[ "$(az group exists --name "$AZURE_RESOURCE_GROUP" --output tsv)" != true ]]; then
  # Provide the operator with status or guidance for guarded prototype cleanup workflow.
  echo "The persistent resource group is missing; nothing has been deleted." >&2
  # Stop guarded prototype cleanup workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the validated group id for subsequent guarded prototype cleanup workflow steps.
group_id="$(az group show --name "$AZURE_RESOURCE_GROUP" --query id --output tsv)"
# Capture the canonical resource-group ID expected for the configured subscription for subsequent guarded prototype cleanup workflow steps.
expected_group="/subscriptions/$AZURE_SUBSCRIPTION_ID/resourceGroups/$AZURE_RESOURCE_GROUP"
# Gate guarded prototype cleanup workflow on the prerequisite expressed in this condition.
if ! jq -en --arg actual "$group_id" --arg expected "$expected_group" \
  '($actual | ascii_downcase) == ($expected | ascii_downcase)' >/dev/null; then
  # Provide the operator with status or guidance for guarded prototype cleanup workflow.
  echo "Resource group ID does not match the configured subscription and group." >&2
  # Stop guarded prototype cleanup workflow when the current validation or operation cannot safely continue.
  exit 1
fi

# Classify only known resources with expected names and ownership tags.
# Untagged children are recognized only when they belong to an identified prototype parent.
# Define a reusable operation for guarded prototype cleanup workflow.
classify() {
  # Extract or validate structured deployment state for guarded prototype cleanup workflow.
  jq -ce --arg group "$group_id" --arg registry "$AZURE_CONTAINER_REGISTRY" \
    --arg sql "$AZURE_SQL_SERVER" --arg storage "$AZURE_STORAGE_ACCOUNT" --arg vault "${RESEND_VAULT_NAME:-}" \
    --arg ai "${AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT:-$AZURE_STORAGE_ACCOUNT-ai}" \
    --arg training "${AZURE_TRAINING_STORAGE_ACCOUNT:-}" --arg sb "${AZURE_SERVICE_BUS_NAMESPACE:-}" \
    --arg public_zone "${PROTOTYPE_DNS_ZONE:-}" '
    [ .[] | select((.type | ascii_downcase) == "microsoft.resources/deploymentstacks" and
      .tags["pd-owner"] == "mortgage-prototype" and
      (.name | startswith("pd-app-")) and
      .tags["pd-target"] == (.name | ltrimstr("pd-app-"))) | .tags["pd-target"] | ascii_downcase ] as $owned_apps |
    def tagged: (.tags.application == "pd-mortgages-demo" and .tags.managedBy == "bicep");
    def oneof($values): . as $v | any($values[]; ascii_downcase == ($v | ascii_downcase));
    def classify:
      (.type | ascii_downcase) as $type |
      (.name | ascii_downcase) as $name |
      if $type == "microsoft.managedidentity/userassignedidentities" and
        ($name | oneof(["mortgage-demo-env-pull", "mortgage-demo-env-mortgages", "mortgage-demo-env-products",
          "mortgage-demo-env-customer-sessions", "mortgage-demo-env-bootstrap", "mortgage-demo-env-staff",
          "mortgage-demo-env-notifications", "mortgage-demo-env-notifications-scaler",
          "mortgage-demo-env-outbox-publisher"])) then "retain"
      elif $type == "microsoft.resources/deploymentstacks" and
        .tags["pd-owner"] == "mortgage-prototype" and
        (($name == "pd-foundation" and .tags["pd-target"] == "foundation") or
         ($name | startswith("pd-app-")) and .tags["pd-target"] == ($name | ltrimstr("pd-app-"))) then "stacks"
      elif $type == "microsoft.insights/scheduledqueryrules" and ($name | oneof(["mortgage-demo-env-server-errors", "alert-pd-mortgage-server-errors"])) and tagged then "alert-rules"
      elif $type == "microsoft.insights/actiongroups" and ($name | oneof(["mortgage-demo-env-alerts", "ag-pd-mortgage-alerts"])) and tagged then "alert-groups"
      elif $type == "microsoft.app/containerapps" and
        (($name | oneof(["products-api", "eligibility-api", "mortgage-api", "staff-web", "mortgages-web",
          "notifications-worker", "outbox-publisher", "mortgage-demo-env-outbox-publisher",
          "ca-pd-mortgage-products-api", "ca-pd-mortgage-eligibility-api", "ca-pd-mortgage-api",
          "ca-pd-mortgage-staff-web", "ca-pd-mortgage-customer-web",
          "ca-pd-mortgage-notifications", "ca-pd-mortgage-outbox-publisher"])) or
         ($owned_apps | index($name) != null)) and tagged then "apps"
      elif $type == "microsoft.app/jobs" and
        ($name | oneof(["mortgage-demo-env-bootstrap", "mortgage-demo-env-outbox-publisher", "job-pd-mortgage-db-bootstrap", "job-pd-mortgage-outbox-recovery"])) and tagged then "apps"
      elif $type == "microsoft.app/managedenvironments" and
        ($name | oneof(["mortgage-demo-env", "mortgage-demo-env-internal", "cae-pd-mortgage-prototype"])) and tagged then "environment"
      elif $type == "microsoft.network/privateendpoints" and
        ($name | oneof([($sql + "-private"), ($storage + "-private"), "pe-pd-mortgage-sql", "pe-pd-mortgage-blob"])) and tagged then "endpoints"
      elif $type == "microsoft.sql/servers" and ($name == ($sql | ascii_downcase)) and tagged then "data"
      elif $type == "microsoft.cognitiveservices/accounts" and ($name == ($ai | ascii_downcase)) and tagged then "retain"
      elif $type == "microsoft.storage/storageaccounts" and
        ($name == (($storage[0:23] + (if $storage | endswith("z") then "y" else "z" end)) | ascii_downcase) or
         ($training != "" and $name == ($training | ascii_downcase))) and tagged then "data"
      elif $type == "microsoft.storage/storageaccounts" and ($name == ($storage | ascii_downcase)) and tagged then "data"
      elif $type == "microsoft.servicebus/namespaces" and
        (($name | test("^mortgage-sb-[a-z0-9]{13}$")) or ($sb != "" and $name == ($sb | ascii_downcase))) and tagged then "data"
      elif $type == "microsoft.keyvault/vaults" and $vault != "" and $name == ($vault | ascii_downcase) and tagged then "retain"
      elif $type == "microsoft.network/dnszones" and $public_zone != "" and
        $name == ($public_zone | ascii_downcase) and .tags.application == "pd-mortgages-demo" and
        .tags.managedBy == "prototype-dns" and .tags["pd-owner"] == "mortgage-prototype" then "retain"
      elif $type == "microsoft.containerregistry/registries" and ($name == ($registry | ascii_downcase)) and tagged then "data"
      elif $type == "microsoft.network/virtualnetworks" and ($name | oneof(["mortgage-demo-env-vnet", "vnet-pd-mortgage-prototype"])) and tagged then "network"
      elif $type == "microsoft.network/privatednszones" and
        ($name | oneof(["privatelink.database.windows.net", "privatelink.blob.core.windows.net"])) and tagged then "dns"
      elif $type == "microsoft.operationalinsights/workspaces" and ($name | oneof(["mortgage-demo-env-logs", "log-pd-mortgage-prototype"])) and tagged then "logs"
      elif $type == "microsoft.network/networkinterfaces" then "nic"
      elif $type == "microsoft.sql/servers/databases" and
        ($name | oneof([($sql + "/master"), ($sql + "/mortgages"), ($sql + "/products"), ($sql + "/customer-sessions"), ($sql + "/notifications"),
          ($sql + "/sqldb-mortgages"), ($sql + "/sqldb-products"), ($sql + "/sqldb-customer-sessions"), ($sql + "/sqldb-notifications")])) then "child"
      elif $type == "microsoft.network/virtualnetworks/subnets" and
        ($name | oneof(["mortgage-demo-env-vnet/container-apps", "mortgage-demo-env-vnet/internal-services",
          "mortgage-demo-env-vnet/private-endpoints", "vnet-pd-mortgage-prototype/snet-pd-mortgage-apps",
          "vnet-pd-mortgage-prototype/snet-pd-mortgage-private"])) then "child"
      elif $type == "microsoft.network/privatednszones/virtualnetworklinks" and
        ($name | oneof(["privatelink.database.windows.net/demo-vnet", "privatelink.blob.core.windows.net/demo-vnet",
          "privatelink.database.windows.net/link-pd-mortgage-vnet", "privatelink.blob.core.windows.net/link-pd-mortgage-vnet"])) then "child"
      elif $type == "microsoft.network/privateendpoints/privatednszonegroups" and
        ($name | oneof([($sql + "-private/default"), ($storage + "-private/default"),
          "pe-pd-mortgage-sql/default", "pe-pd-mortgage-blob/default"])) then "child"
      elif $type == "microsoft.storage/storageaccounts/blobservices" and $name == (($storage + "/default") | ascii_downcase) then "child"
      elif $type == "microsoft.storage/storageaccounts/blobservices/containers" and
        ($name | oneof([($storage + "/default/mortgage-documents"), ($storage + "/default/data-protection"), ($storage + "/default/staff-data-protection")])) then "child"
      elif $type == "microsoft.servicebus/namespaces/queues" and
        (($name | test("^mortgage-sb-[a-z0-9]{13}/(submission-notifications|outbox-wakeups)$")) or
         ($sb != "" and ($name | oneof([($sb + "/queue-submission-notifications"), ($sb + "/queue-outbox-wakeups")])))) then "child"
      else "unknown" end;
    if type != "array" then error("Resource listing is not an array") else
      map(if (.id | type != "string") or (.name | type != "string") or (.type | type != "string") or
        ((.id | ascii_downcase | startswith(($group | ascii_downcase) + "/providers/")) | not)
        then error("Invalid or out-of-scope resource in listing")
        else
         . + {category: classify} |
          if .category != "child" and .category != "unknown" and
            ((.id | ascii_downcase) != (($group + "/providers/" + .type + "/" + .name) | ascii_downcase))
          then error("Resource ID does not match its type and name") else
            . end
        end) as $classified |
      $classified | map(
        if .category == "unknown" then
          (.id | ascii_downcase) as $id |
          if any($classified[];
            (.id | ascii_downcase) as $parent |
            .category == "retain" and ((.type | ascii_downcase) == "microsoft.keyvault/vaults" or
              (.type | ascii_downcase) == "microsoft.cognitiveservices/accounts") and
            ($id | startswith($parent + "/")))
          then .category = "retain"
          elif any($classified[];
            (.id | ascii_downcase) as $parent |
            .category == "retain" and (.type | ascii_downcase) == "microsoft.network/dnszones" and
            ($id | startswith($parent + "/"))) and
            ((.type | ascii_downcase) | test("^microsoft.network/dnszones/(ns|soa|cname|txt)$")) and
            ((.name | ascii_downcase) | test("/(@|staff|apply|asuid[.]staff|asuid[.]apply)$"))
          then .category = "retain"
          elif any($classified[];
            (.id | ascii_downcase) as $parent |
            (.category == "apps" or .category == "environment" or .category == "endpoints" or
             .category == "data" or .category == "network" or .category == "dns" or .category == "logs") and
            ($id | startswith($parent + "/")))
          then .category = "child" else
            . end
        else
         . end)
    end'
}

inventory() {
  local listed stacks
  listed="$(az resource list --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
  stacks="$(az stack group list --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
  jq -cn --argjson listed "$listed" --argjson stacks "$stacks" '
    def is_stack: (.type | type == "string" and ascii_downcase == "microsoft.resources/deploymentstacks");
    if ($listed | type) != "array" or ($stacks | type) != "array" then
      error("Resource or stack listing is not an array")
    elif any($stacks[]; (is_stack | not)) then
      error("Stack listing contains an invalid resource type")
    elif ([$stacks[].id | ascii_downcase] | unique | length) != ($stacks | length) then
      error("Stack listing contains duplicate IDs")
    elif any($listed[] | select(is_stack); . as $listed_stack |
      any($stacks[]; (.id | ascii_downcase) == ($listed_stack.id | ascii_downcase) and
        .name == $listed_stack.name and .tags == $listed_stack.tags) | not) then
      error("Resource and stack listings disagree")
    else
      [$listed[] | select(is_stack | not)] + $stacks
    end' | classify
}

# Complete discovery and validation before the first destructive action.
# Capture the validated resources for subsequent guarded prototype cleanup workflow steps.
resources="$(inventory)"
# Gate guarded prototype cleanup workflow on the prerequisite expressed in this condition.
if jq -e 'any(.[]; .category == "unknown")' <<< "$resources" >/dev/null; then
  # Provide the operator with status or guidance for guarded prototype cleanup workflow.
  echo "Unrecognized resources found; nothing has been deleted. Review these resources and their costs:" >&2
  # Extract or validate structured deployment state for guarded prototype cleanup workflow.
  jq -r '.[] | select(.category == "unknown") | .id' <<< "$resources" >&2
  # Stop guarded prototype cleanup workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Validate every stack's exact ID, owner, target and managed-resource scope before detaching.
# Retry the guarded prototype cleanup workflow check until the remote or local state is ready.
while IFS= read -r stack_name; do
  # Capture the deployment-stack name derived from the service key for subsequent guarded prototype cleanup workflow steps.
  stack="$(az stack group show --resource-group "$AZURE_RESOURCE_GROUP" --name "$stack_name" --output json)"
  # Gate guarded prototype cleanup workflow on the prerequisite expressed in this condition.
  if ! jq -e --arg name "$stack_name" --arg group "$group_id" '
    (.id | type == "string" and ascii_downcase == (($group + "/providers/Microsoft.Resources/deploymentStacks/" + $name) | ascii_downcase)) and
    .tags["pd-owner"] == "mortgage-prototype" and
    (.resources | type == "array" and all(.[];
      (.id | type == "string" and (ascii_downcase | startswith(($group | ascii_downcase) + "/providers/"))))) and
    (if $name == "pd-foundation" then
      .tags["pd-target"] == "foundation" else
      ($name | ltrimstr("pd-app-")) as $target |
      .tags["pd-target"] == $target and
      (.resources |
        (if $target == "database-bootstrap" then
          length == 1 and
          ((.[0].id | ascii_downcase) as $id |
            $id == ($group + "/providers/Microsoft.App/jobs/mortgage-demo-env-bootstrap" | ascii_downcase) or
            $id == ($group + "/providers/Microsoft.App/jobs/job-pd-mortgage-db-bootstrap" | ascii_downcase))
         elif $target == "outbox-publisher" then
          (map(.id | ascii_downcase) | sort) as $ids |
            $ids == [($group + "/providers/Microsoft.App/containerApps/outbox-publisher" | ascii_downcase)] or
            $ids == [($group + "/providers/Microsoft.App/containerApps/ca-pd-mortgage-outbox-publisher" | ascii_downcase)] or
            $ids == [($group + "/providers/Microsoft.App/jobs/mortgage-demo-env-outbox-publisher" | ascii_downcase)] or
            $ids == ([($group + "/providers/Microsoft.App/containerApps/ca-pd-mortgage-outbox-publisher" | ascii_downcase),
                      ($group + "/providers/Microsoft.App/jobs/job-pd-mortgage-outbox-recovery" | ascii_downcase)] | sort)
         else
          length == 1 and
          (({"products-api":"ca-pd-mortgage-products-api", "eligibility-api":"ca-pd-mortgage-eligibility-api",
            "mortgage-api":"ca-pd-mortgage-api", "notifications-worker":"ca-pd-mortgage-notifications",
            "mortgages-web":"ca-pd-mortgage-customer-web", "staff-web":"ca-pd-mortgage-staff-web"}[$target]) as $mapped |
          (.[0].id | ascii_downcase) as $id |
          $id == ($group + "/providers/Microsoft.App/containerApps/" + $target | ascii_downcase) or
          ($mapped != null and $id == ($group + "/providers/Microsoft.App/containerApps/" + $mapped | ascii_downcase)))
         end))
     end)
  ' <<< "$stack" >/dev/null; then
    # Provide the operator with status or guidance for guarded prototype cleanup workflow.
    echo "Stack $stack_name has invalid ownership or resource scope; nothing has been deleted." >&2
    # Stop guarded prototype cleanup workflow when the current validation or operation cannot safely continue.
    exit 1
  fi
# Perform the next required step in guarded prototype cleanup workflow.
done < <(jq -r '.[] | select(.category == "stacks") | .name' <<< "$resources")

# Private endpoints create untagged NICs; verify each NIC belongs to one of the selected endpoints.
# Retry the guarded prototype cleanup workflow check until the remote or local state is ready.
while IFS= read -r nic_id; do
  # Capture the validated endpoint for subsequent guarded prototype cleanup workflow steps.
  endpoint="$(az network nic show --ids "$nic_id" --query privateEndpoint.id --output tsv)"
  # Gate guarded prototype cleanup workflow on the prerequisite expressed in this condition.
  if ! jq -en --arg endpoint "$endpoint" --arg group "$group_id" --arg sql "$AZURE_SQL_SERVER" --arg storage "$AZURE_STORAGE_ACCOUNT" --argjson resources "$resources" '
    ($endpoint | ascii_downcase) as $actual |
    [($group + "/providers/Microsoft.Network/privateEndpoints/" + $sql + "-private"),
     ($group + "/providers/Microsoft.Network/privateEndpoints/" + $storage + "-private"),
     ($group + "/providers/Microsoft.Network/privateEndpoints/pe-pd-mortgage-sql"),
     ($group + "/providers/Microsoft.Network/privateEndpoints/pe-pd-mortgage-blob")] |
    any(.[]; (ascii_downcase) == $actual) and
    any($resources[]; .category == "endpoints" and (.id | ascii_downcase) == $actual)
  ' >/dev/null; then
    # Provide the operator with status or guidance for guarded prototype cleanup workflow.
    echo "Unrecognized network interface $nic_id; nothing has been deleted." >&2
    # Stop guarded prototype cleanup workflow when the current validation or operation cannot safely continue.
    exit 1
  fi
# Perform the next required step in guarded prototype cleanup workflow.
done < <(jq -r '.[] | select(.category == "nic") | .id' <<< "$resources")

# Azure DNS links are listed separately from resource-group discovery, so validate their IDs too.
# Capture the validated dns links for subsequent guarded prototype cleanup workflow steps.
dns_links='[]'
# Retry the guarded prototype cleanup workflow check until the remote or local state is ready.
while IFS= read -r zone_name; do
  # Capture the validated links for subsequent guarded prototype cleanup workflow steps.
  links="$(az network private-dns link vnet list --resource-group "$AZURE_RESOURCE_GROUP" \
    --zone-name "$zone_name" --output json)"
  # Gate guarded prototype cleanup workflow on the prerequisite expressed in this condition.
  if ! jq -e --arg zone "$group_id/providers/Microsoft.Network/privateDnsZones/$zone_name" '
      type == "array" and all(.[];
        (.name | type == "string" and length > 0) and
        (.name as $name | .id | type == "string" and
          ascii_downcase == (($zone + "/virtualNetworkLinks/" + $name) | ascii_downcase)))
    ' <<< "$links" >/dev/null; then
    # Provide the operator with status or guidance for guarded prototype cleanup workflow.
    echo "Unrecognized or invalid virtual network link in DNS zone $zone_name; nothing has been deleted." >&2
    # Stop guarded prototype cleanup workflow when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Capture the validated dns links for subsequent guarded prototype cleanup workflow steps.
  dns_links="$(jq -cn --argjson existing "$dns_links" --argjson links "$links" '$existing + $links')"
# Perform the next required step in guarded prototype cleanup workflow.
done < <(jq -r '.[] | select(.category == "dns") | .name' <<< "$resources")

# An old Azure public zone may remain during migration, but it must be empty.
if jq -e 'any(.[]; .category == "retain" and (.type | ascii_downcase) == "microsoft.network/dnszones")' <<< "$resources" >/dev/null; then
  zone_records="$(az network dns record-set list --resource-group "$AZURE_RESOURCE_GROUP" \
    --zone-name "$PROTOTYPE_DNS_ZONE" --output json)"
  if ! jq -e 'type == "array" and length == 2 and
    ([.[] | select(.name == "@" and (.type | ascii_downcase) == "microsoft.network/dnszones/ns")] | length == 1) and
    ([.[] | select(.name == "@" and (.type | ascii_downcase) == "microsoft.network/dnszones/soa")] | length == 1)
  ' <<< "$zone_records" >/dev/null; then
    echo "The retained Azure public DNS zone contains records; inspect them before deleting resources." >&2
    exit 1
  fi
fi

# Validate public records before changing callbacks or resources.
if [[ -n "${PROTOTYPE_DNS_ZONE:-}" ]]; then
  DNS_ACTION=check-cleanup bash "$(dirname "$0")/prototype-dns.sh"
fi

# Remove only this deployment's staff callback URLs, preserving other app registrations settings.
# Gate guarded prototype cleanup workflow on the prerequisite expressed in this condition.
staff_names="$(jq -ce '[.[] | select(.category == "apps" and (.type | ascii_downcase) == "microsoft.app/containerapps" and
  ((.name | ascii_downcase) == "staff-web" or (.name | ascii_downcase) == "ca-pd-mortgage-staff-web")) | .name]' <<< "$resources")"
if [[ "$(jq 'length' <<< "$staff_names")" -gt 1 ]]; then
  echo "Multiple staff apps found; nothing has been deleted." >&2
  exit 1
fi
if [[ "$(jq 'length' <<< "$staff_names")" == 1 ]]; then
  # Capture the validated staff container for subsequent guarded prototype cleanup workflow steps.
  staff_container="$(az containerapp show --name "$(jq -r '.[0]' <<< "$staff_names")" --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
  # Gate guarded prototype cleanup workflow on the prerequisite expressed in this condition.
  if ! jq -e --arg client "$STAFF_CLIENT_ID" '
    any(.properties.template.containers[0].env[]?; .name == "AzureAd__ClientId" and .value == $client)
  ' <<< "$staff_container" >/dev/null; then
    # Provide the operator with status or guidance for guarded prototype cleanup workflow.
    echo "The deployed staff app does not match STAFF_CLIENT_ID; no resources were deleted." >&2
    # Stop guarded prototype cleanup workflow when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Capture the validated staff fqdn for subsequent guarded prototype cleanup workflow steps.
  staff_fqdn="$(jq -er '.properties.configuration.ingress.fqdn | select(type == "string" and length > 0)' <<< "$staff_container")"
  # Gate guarded prototype cleanup workflow on the prerequisite expressed in this condition.
  if [[ ! "$staff_fqdn" =~ ^[A-Za-z0-9][A-Za-z0-9.-]*$ ]]; then
    # Provide the operator with status or guidance for guarded prototype cleanup workflow.
    echo "The deployed staff app returned an invalid hostname; no resources were deleted." >&2
    # Stop guarded prototype cleanup workflow when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Capture the validated staff app for subsequent guarded prototype cleanup workflow steps.
  staff_app="$(az ad app show --id "$STAFF_CLIENT_ID" --output json)"
  # Capture the validated staff id for subsequent guarded prototype cleanup workflow steps.
  staff_id="$(jq -er '.id | select(type == "string" and length > 0)' <<< "$staff_app")"
  # Capture the validated signin for subsequent guarded prototype cleanup workflow steps.
  signin="https://$staff_fqdn/signin-oidc"
  # Capture the validated signout for subsequent guarded prototype cleanup workflow steps.
  signout="https://$staff_fqdn/signout-callback-oidc"
  callbacks="$(jq -cn --arg signin "$signin" --arg signout "$signout" '[$signin, $signout]')"
  if [[ -n "${PROTOTYPE_DNS_ZONE:-}" ]]; then
    callbacks="$(jq -c --arg host "staff.$PROTOTYPE_DNS_ZONE" \
      '. + ["https://" + $host + "/signin-oidc", "https://" + $host + "/signout-callback-oidc"]' <<< "$callbacks")"
  fi
  # Capture the validated staff update for subsequent guarded prototype cleanup workflow steps.
  staff_update="$(jq -ce --argjson callbacks "$callbacks" '
    (.web.redirectUris // []) as $uris |
    if ($uris | type == "array" and all(.[]; type == "string")) and
       ((.web.redirectUriSettings // []) | type == "array" and all(.[]; .index == null)) then
      {web: (((.web // {}) | del(.redirectUriSettings)) + {redirectUris:($uris | map(. as $uri | select(($callbacks | index($uri)) == null)))})}
    else error("Invalid or indexed staff redirect settings") end
  ' <<< "$staff_app")"
  # Gate guarded prototype cleanup on the prerequisite being checked here.
  if jq -e --argjson callbacks "$callbacks" '
    (.web.redirectUris // []) as $uris | any($callbacks[]; . as $callback | ($uris | index($callback)) != null)
  ' <<< "$staff_app" >/dev/null; then
    # Use the Azure or GitHub result required by guarded prototype cleanup.
    az rest --method patch --url "https://graph.microsoft.com/v1.0/applications/$staff_id" --body "$staff_update" --output none
    # Record state needed by subsequent steps in guarded prototype cleanup.
    callbacks_verified=false
    # Apply the guarded prototype cleanup step to each item in this declared set.
    for ((attempt=1; attempt<=6; attempt++)); do
      # Record state needed by subsequent steps in guarded prototype cleanup.
      staff_after="$(az ad app show --id "$STAFF_CLIENT_ID" --output json)"
      # Gate guarded prototype cleanup on the prerequisite being checked here.
      if jq -e --argjson before "$staff_app" --argjson callbacks "$callbacks" '
        .web as $web | (.web.redirectUris // []) as $uris |
        all($callbacks[]; . as $callback | ($uris | index($callback)) == null) and
        all(($before.web.redirectUris // [])[] | . as $uri | select(($callbacks | index($uri)) == null);
          . as $old | ($uris | index($old)) != null) and
        all((($before.web // {}) | to_entries[] | select(.key != "redirectUris" and .key != "redirectUriSettings")); . as $entry | $web[$entry.key] == $entry.value)
      ' <<< "$staff_after" >/dev/null; then
        # Record state needed by subsequent steps in guarded prototype cleanup.
        callbacks_verified=true
        # Perform the next required step in guarded prototype cleanup.
        break
      fi
      # Perform the next required step in guarded prototype cleanup.
      sleep 5
    done
    # Gate guarded prototype cleanup on the prerequisite being checked here.
    if [[ "$callbacks_verified" != true ]]; then
      # Provide the operator with status or guidance for guarded prototype cleanup.
      echo "Staff callback removal could not be verified; inspect the registration. No resources were deleted." >&2
      # Stop guarded prototype cleanup when the current validation or operation cannot safely continue.
      exit 1
    fi
  fi
elif [[ -n "${PROTOTYPE_DNS_ZONE:-}" ]]; then
  # Without the app, its registration ownership cannot be checked safely.
  staff_app="$(az ad app show --id "$STAFF_CLIENT_ID" --output json)"
  staff_target="$(DNS_ACTION=staff-target bash "$(dirname "$0")/prototype-dns.sh")"
  if ! jq -en --argjson app "$staff_app" --arg target "$staff_target" \
    --arg host "staff.$PROTOTYPE_DNS_ZONE" '
      ($app.web.redirectUris // []) as $uris |
      if ($uris | type != "array" or any(.[]; type != "string")) then
        error("Invalid staff redirect URI list")
      else
        ([$host] + (if $target == "" then [] else [$target] end)) as $hosts |
        all($hosts[]; . as $hostname |
          all(["/signin-oidc", "/signout-callback-oidc"][]; . as $path |
            ($uris | index("https://" + $hostname + $path)) == null))
      end
    ' >/dev/null; then
    echo "Staff app is missing and its callbacks cannot be safely removed; inspect the app registration before retrying." >&2
    exit 1
  fi
  echo "Staff app is missing; inspect the app registration for any remaining generated-host callbacks." >&2
fi

# Remove owned public records before deleting their Container App targets.
if [[ -n "${PROTOTYPE_DNS_ZONE:-}" ]]; then
  DNS_ACTION=cleanup bash "$(dirname "$0")/prototype-dns.sh"
fi

# Detach ownership before deleting resources directly in dependency order.
# This is destructive: database rows, blobs and queue messages are permanently removed.
echo "Deleting recognized prototype resources from $group_id. Databases, blobs and queue data will be lost."
# Retry the guarded prototype cleanup check until the required state is reached.
while IFS= read -r stack_name; do
  # Provide the operator with status or guidance for guarded prototype cleanup.
  echo "Detaching deployment stack $stack_name."
  # Use the Azure or GitHub result required by guarded prototype cleanup.
  az stack group delete --resource-group "$AZURE_RESOURCE_GROUP" --name "$stack_name" \
    --action-on-unmanage detachAll --yes --output none
# Perform the next required step in guarded prototype cleanup.
done < <(jq -r '.[] | select(.category == "stacks") | .name' <<< "$resources")
# Apply the guarded prototype cleanup step to each item in this declared set.
for category in alert-rules alert-groups apps environment endpoints data dns-links network dns logs; do
  # Gate guarded prototype cleanup on the prerequisite being checked here.
  if [[ "$category" == dns-links ]]; then
    # Retry the guarded prototype cleanup check until the required state is reached.
    while IFS= read -r id; do
      # Provide the operator with status or guidance for guarded prototype cleanup.
      echo "Deleting $id"
      # Use the Azure or GitHub result required by guarded prototype cleanup.
      az network private-dns link vnet delete --ids "$id" --yes
    # Perform the next required step in guarded prototype cleanup.
    done < <(jq -r '.[].id' <<< "$dns_links")
    # Perform the next required step in guarded prototype cleanup.
    continue
  fi
  # Retry the guarded prototype cleanup check until the required state is reached.
  while IFS= read -r id; do
    # Provide the operator with status or guidance for guarded prototype cleanup.
    echo "Deleting $id"
    # Gate guarded prototype cleanup on the prerequisite being checked here.
    if [[ "$category" == logs ]]; then
      # Use the Azure or GitHub result required by guarded prototype cleanup.
      az monitor log-analytics workspace delete --ids "$id" --force --yes
    # Handle the alternate path when the preceding condition does not match.
    else
      # Use the Azure or GitHub result required by guarded prototype cleanup.
      az resource delete --ids "$id"
    fi
  # Perform the next required step in guarded prototype cleanup.
  done < <(jq -r --arg category "$category" '.[] | select(.category == $category) | .id' <<< "$resources")
done

# Re-scan after cleanup; report success only when every remaining resource is intentionally retained.
remaining="$(inventory)"
# Gate guarded prototype cleanup on the prerequisite being checked here.
if jq -e 'any(.[]; .category != "retain")' <<< "$remaining" >/dev/null; then
  # Provide the operator with status or guidance for guarded prototype cleanup.
  echo "Resources remain after cleanup; inspect them and their costs before retrying:" >&2
  # Extract or validate structured state required by guarded prototype cleanup.
  jq -r '.[] | select(.category != "retain") | .id' <<< "$remaining" >&2
  # Stop guarded prototype cleanup when the current validation or operation cannot safely continue.
  exit 1
fi
# Provide the operator with status or guidance for guarded prototype cleanup.
echo "Recognized resources deleted. The resource group, managed identities, Document Intelligence account, configured Resend vault and any retained Azure public DNS zone remain."
# Provide the operator with status or guidance for guarded prototype cleanup.
echo "Check Cost Management for delayed charges, soft-deleted data, and resources outside this group."
# Gate guarded prototype cleanup on the prerequisite being checked here.
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  # Provide the operator with status or guidance for guarded prototype cleanup.
  printf '## Prototype resources deleted\n\nResource group, managed identities, Document Intelligence account, configured Resend vault and any retained Azure public DNS zone retained. Check Cost Management for remaining charges and resources outside the group.\n' >> "$GITHUB_STEP_SUMMARY"
fi
