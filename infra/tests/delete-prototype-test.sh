#!/usr/bin/env bash
# Set up or exercise the behavior covered by this regression test.
set -euo pipefail
# Mock destructive Azure operations to check cleanup scope, ordering and refusal paths.

# Configure the test inputs or expected state for the scenario under test.
root="$(cd "$(dirname "$0")/../.." && pwd)"
# Configure the test inputs or expected state for the scenario under test.
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-delete-test.XXXXXXXX")"
# Set up or clean the isolated resources required by this test scenario.
trap 'rm -f -- "$test_dir/az" "$test_dir/sleep" "$test_dir/python3" "$test_dir/resources" "$test_dir/resources.new" "$test_dir/links" "$test_dir/links.new" "$test_dir/staff" "$test_dir/staff.new" "$test_dir/dns" "$test_dir/dns.new" "$test_dir/log" "$test_dir/output"; rmdir "$test_dir"' EXIT

# Prepare the fixture or captured output used by the following regression checks.
cat > "$test_dir/az" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$TEST_LOG"
case "$*" in
  "account show --query id --output tsv") echo "${TEST_SUBSCRIPTION:-subscription-id}" ;;
  "group exists --name test-rg --output tsv") echo true ;;
  "group show --name test-rg --query id --output tsv") echo /subscriptions/subscription-id/resourceGroups/test-rg ;;
  "resource list --resource-group test-rg --output json")
    if [[ "${TEST_RESOURCE_INCLUDES_STACKS:-false}" == true ]]; then
      jq 'map(if .type == "Microsoft.Resources/deploymentStacks" and env.TEST_DIFFERENT_STACK_TAGS == "true"
        then .tags["pd-owner"] = "other" else . end)' "$TEST_STATE/resources"
    else
      jq '[.[] | select(.type != "Microsoft.Resources/deploymentStacks")]' "$TEST_STATE/resources"
    fi ;;
  "stack group list --resource-group test-rg --output json")
    if [[ "${TEST_FAIL_STACK_LIST:-false}" == true ]]; then exit 1; fi
    jq '[.[] | select(.type == "Microsoft.Resources/deploymentStacks")]' "$TEST_STATE/resources" ;;
  "network dns zone list --resource-group test-rg --output json")
    echo '[{"name":"prototype.example"}]' ;;
  "network dns zone show --resource-group test-rg --name prototype.example --output json")
    echo '{"id":"/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.Network/dnsZones/prototype.example","tags":{"application":"pd-mortgages-demo","managedBy":"prototype-dns","pd-owner":"mortgage-prototype"},"nameServers":["ns1.example","ns2.example"]}' ;;
  "network dns record-set list --resource-group test-rg --zone-name prototype.example --output json")
    if [[ "${TEST_DNS_RECORDS:-empty}" == occupied ]]; then
      echo '[{"name":"@","type":"Microsoft.Network/dnsZones/NS"},{"name":"@","type":"Microsoft.Network/dnsZones/SOA"},{"name":"staff","type":"Microsoft.Network/dnsZones/CNAME"}]'
    else
      echo '[{"name":"@","type":"Microsoft.Network/dnsZones/NS"},{"name":"@","type":"Microsoft.Network/dnsZones/SOA"}]'
    fi ;;
  "rest --method delete "*)
    if [[ "${TEST_FAIL_DNS_DELETE:-false}" == true ]]; then exit 1; fi
    url="$5"
    id="${url#https://management.azure.com}"
    id="${id%%\?*}"
    jq --arg id "$id" 'map(select(.id != $id))' "$TEST_STATE/dns" > "$TEST_STATE/dns.new"
    mv "$TEST_STATE/dns.new" "$TEST_STATE/dns" ;;
  "stack group show --resource-group test-rg --name "*" --output json")
    name="$7"
    jq -cn --arg name "$name" '{
      id:("/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.Resources/deploymentStacks/" + $name),
      tags:{"pd-owner":"mortgage-prototype","pd-target":(if $name == "pd-foundation" then "foundation" else ($name | ltrimstr("pd-app-")) end)},
      resources:([{id:(if $name == "pd-foundation" then
        "/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.Network/virtualNetworks/mortgage-demo-env-vnet"
        elif $name == "pd-app-mortgage-api" and env.TEST_RENAMED_STACK == "true" then
          "/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.App/containerApps/ca-pd-mortgage-api"
        elif $name == "pd-app-outbox-publisher" and env.TEST_RECOVERY_STACK == "true" then
          "/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.App/containerApps/ca-pd-mortgage-outbox-publisher"
        else "/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.App/containerApps/" + ($name | ltrimstr("pd-app-")) end)}]
        + (if $name == "pd-app-outbox-publisher" and env.TEST_RECOVERY_STACK == "true" then
          [{id:("/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.App/jobs/" +
            (if env.TEST_FOREIGN_RECOVERY == "true" then "foreign-job" else "job-pd-mortgage-outbox-recovery" end))}]
          else [] end))
    }' ;;
  "stack group delete --resource-group test-rg --name "*" --action-on-unmanage detachAll --yes --output none")
    if [[ "${TEST_LEAVE_STACK:-false}" == true ]]; then exit 0; fi
    name="$7"
    jq --arg name "$name" 'map(select(.name != $name))' "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
    mv "$TEST_STATE/resources.new" "$TEST_STATE/resources" ;;
  "containerapp show --name staff-web --resource-group test-rg --output json")
    echo '{"properties":{"configuration":{"ingress":{"fqdn":"staff.example"}},"template":{"containers":[{"env":[{"name":"AzureAd__ClientId","value":"staff-client"}]}]}}}' ;;
  "ad app show --id staff-client --output json") cat "$TEST_STATE/staff" ;;
  "rest --method patch "*)
    if [[ "${TEST_FAIL_GRAPH:-false}" == true ]]; then exit 1; fi
    while [[ $# -gt 0 ]]; do
      if [[ "$1" == --body ]]; then body="$2"; break; fi
      shift
    done
    jq -e '.web.homePageUrl == "https://existing.example" and (.web | has("redirectUriSettings") | not) and .web.redirectUris == ["https://localhost:7241/signin-oidc"]' <<< "$body" >/dev/null
    jq --argjson body "$body" '.web = ($body.web + {redirectUriSettings: [$body.web.redirectUris[] | {uri: ., index: null}]})' "$TEST_STATE/staff" > "$TEST_STATE/staff.new"
    mv "$TEST_STATE/staff.new" "$TEST_STATE/staff" ;;
  "network nic show --ids "*)
    if [[ "${TEST_FOREIGN_NIC:-false}" == true ]]; then echo /subscriptions/elsewhere; else
      echo "/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.Network/privateEndpoints/${TEST_NIC_ENDPOINT:-sql-server-private}"
    fi ;;
  "network private-dns link vnet list --resource-group test-rg --zone-name "*" --output json")
    if [[ "${TEST_FAIL_LINK_LIST:-false}" == true ]]; then exit 1; fi
    jq --arg zone "$9" '[.[] | select(.zone == $zone) | del(.zone)]' "$TEST_STATE/links" ;;
  "network private-dns link vnet delete --ids "*" --yes")
    if [[ "${TEST_FAIL_LINK_DELETE:-false}" == true ]]; then exit 1; fi
    jq --arg id "$7" 'map(select(.id != $id))' "$TEST_STATE/links" > "$TEST_STATE/links.new"
    mv "$TEST_STATE/links.new" "$TEST_STATE/links" ;;
  "resource delete --ids "*)
    if [[ "${TEST_FAIL_DELETE:-false}" == true ]]; then exit 1; fi
    if [[ "${TEST_LEAVE_RESOURCE:-false}" == true ]]; then exit 0; fi
    id="$4"
    if [[ "$id" == *"/privateDnsZones/"* ]] && jq -e --arg zone "$id" \
      'any(.[]; .id | startswith($zone + "/"))' "$TEST_STATE/links" >/dev/null; then
      echo "DNS zone still has a virtual network link." >&2; exit 1
    fi
    jq --arg id "$id" 'map(select(.id != $id and (.id | startswith($id + "/") | not) and
      (if (($id | endswith("/privateEndpoints/sql-server-private")) or
          ($id | endswith("/privateEndpoints/pe-pd-mortgage-sql"))) then .type != "Microsoft.Network/networkInterfaces" else true end)))' \
      "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
    mv "$TEST_STATE/resources.new" "$TEST_STATE/resources" ;;
  "monitor log-analytics workspace delete --ids "*" --force --yes")
    if [[ "${TEST_FAIL_DELETE:-false}" == true ]]; then exit 1; fi
    if [[ "${TEST_LEAVE_RESOURCE:-false}" == true ]]; then exit 0; fi
    jq 'map(select(.type != "Microsoft.OperationalInsights/workspaces"))' "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
    mv "$TEST_STATE/resources.new" "$TEST_STATE/resources" ;;
  *) echo "Unexpected az invocation: $*" >&2; exit 1 ;;
esac
MOCK
# Prepare the fixture or captured output used by the following regression checks.
cat > "$test_dir/sleep" <<'MOCK'
#!/usr/bin/env bash
exit 0
MOCK
cat > "$test_dir/python3" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1" == */cloudflare_dns.py ]]
action="$2"
if [[ "$action" == check-cleanup && "${TEST_FAIL_DNS_CHECK:-false}" == true ]]; then exit 1; fi
if ! jq -e 'all(.[]; .name == "@" or
  (.metadata["pd-owner"] == "mortgage-prototype" and .CNAMERecord.cname == .metadata["pd-value"]))' "$TEST_STATE/dns" >/dev/null; then
  exit 1
fi
case "$action" in
  check-cleanup) echo "cloudflare check-cleanup" >> "$TEST_LOG" ;;
  staff-target) jq -r '.[] | select(.name == "staff") | .CNAMERecord.cname' "$TEST_STATE/dns" ;;
  cleanup)
    if [[ "${TEST_FAIL_DNS_DELETE:-false}" == true ]]; then exit 1; fi
    echo "cloudflare cleanup" >> "$TEST_LOG"
    jq 'map(select(.name == "@"))' "$TEST_STATE/dns" > "$TEST_STATE/dns.new"
    mv "$TEST_STATE/dns.new" "$TEST_STATE/dns" ;;
  *) exit 1 ;;
esac
MOCK
# Set up or clean the isolated resources required by this test scenario.
chmod +x "$test_dir/az" "$test_dir/sleep" "$test_dir/python3"
# Configure the test inputs or expected state for the scenario under test.
export PATH="$test_dir:$PATH" TEST_LOG="$test_dir/log" TEST_STATE="$test_dir" \
  AZURE_SUBSCRIPTION_ID=subscription-id AZURE_RESOURCE_GROUP=test-rg AZURE_CONTAINER_REGISTRY=registryname \
  AZURE_SQL_SERVER=sql-server AZURE_STORAGE_ACCOUNT=storageaccount STAFF_CLIENT_ID=staff-client

# Each run begins from a known resource inventory and staff registration fixture.
# Set up or exercise the behavior covered by this regression test.
reset_state() {
  # Set up or exercise the behavior covered by this regression test.
  : > "$TEST_LOG"
  echo '[]' > "$TEST_STATE/dns"
  # Report the test result or a focused failure reason to the test runner.
  echo '{"id":"staff-object","web":{"homePageUrl":"https://existing.example","redirectUris":["https://localhost:7241/signin-oidc","https://staff.example/signin-oidc","https://staff.example/signout-callback-oidc"],"redirectUriSettings":[{"uri":"https://localhost:7241/signin-oidc","index":null},{"uri":"https://staff.example/signin-oidc","index":null},{"uri":"https://staff.example/signout-callback-oidc","index":null}]}}' > "$TEST_STATE/staff"
  # Verify the resulting state and ensure this regression scenario behaves as expected.
  jq -n '
    "/subscriptions/subscription-id/resourceGroups/test-rg/providers/" as $prefix |
    {application:"pd-mortgages-demo",managedBy:"bicep"} as $tags |
    [
      {id:($prefix + "Microsoft.ManagedIdentity/userAssignedIdentities/mortgage-demo-env-mortgages"),type:"Microsoft.ManagedIdentity/userAssignedIdentities",name:"mortgage-demo-env-mortgages"},
      {id:($prefix + "Microsoft.ManagedIdentity/userAssignedIdentities/mortgage-demo-env-notifications"),type:"Microsoft.ManagedIdentity/userAssignedIdentities",name:"mortgage-demo-env-notifications"},
      {id:($prefix + "Microsoft.ManagedIdentity/userAssignedIdentities/mortgage-demo-env-notifications-scaler"),type:"Microsoft.ManagedIdentity/userAssignedIdentities",name:"mortgage-demo-env-notifications-scaler"},
      {id:($prefix + "Microsoft.ManagedIdentity/userAssignedIdentities/mortgage-demo-env-outbox-publisher"),type:"Microsoft.ManagedIdentity/userAssignedIdentities",name:"mortgage-demo-env-outbox-publisher"},
      {id:($prefix + "Microsoft.App/containerApps/mortgage-api"),type:"Microsoft.App/containerApps",name:"mortgage-api",tags:$tags},
      {id:($prefix + "Microsoft.App/containerApps/notifications-worker"),type:"Microsoft.App/containerApps",name:"notifications-worker",tags:$tags},
      {id:($prefix + "Microsoft.App/containerApps/outbox-publisher"),type:"Microsoft.App/containerApps",name:"outbox-publisher",tags:$tags},
      {id:($prefix + "Microsoft.App/containerApps/mortgage-demo-env-outbox-publisher"),type:"Microsoft.App/containerApps",name:"mortgage-demo-env-outbox-publisher",tags:$tags},
      {id:($prefix + "Microsoft.App/jobs/mortgage-demo-env-outbox-publisher"),type:"Microsoft.App/jobs",name:"mortgage-demo-env-outbox-publisher",tags:$tags},
      {id:($prefix + "Microsoft.App/containerApps/staff-web"),type:"Microsoft.App/containerApps",name:"staff-web",tags:$tags},
      {id:($prefix + "Microsoft.App/managedEnvironments/mortgage-demo-env"),type:"Microsoft.App/managedEnvironments",name:"mortgage-demo-env",tags:$tags},
      {id:($prefix + "Microsoft.App/managedEnvironments/mortgage-demo-env-internal"),type:"Microsoft.App/managedEnvironments",name:"mortgage-demo-env-internal",tags:$tags},
      {id:($prefix + "Microsoft.Network/privateEndpoints/sql-server-private"),type:"Microsoft.Network/privateEndpoints",name:"sql-server-private",tags:$tags},
      {id:($prefix + "Microsoft.Network/networkInterfaces/sql-nic"),type:"Microsoft.Network/networkInterfaces",name:"sql-nic"},
      {id:($prefix + "Microsoft.Sql/servers/sql-server"),type:"Microsoft.Sql/servers",name:"sql-server",tags:$tags},
      {id:($prefix + "Microsoft.Storage/storageAccounts/storageaccount"),type:"Microsoft.Storage/storageAccounts",name:"storageaccount",tags:$tags},
      {id:($prefix + "Microsoft.Storage/storageAccounts/storageaccount/blobServices/default/containers/mortgage-documents"),type:"Microsoft.Storage/storageAccounts/blobServices/containers",name:"storageaccount/default/mortgage-documents"},
      {id:($prefix + "Microsoft.ServiceBus/namespaces/mortgage-sb-123456789abcd"),type:"Microsoft.ServiceBus/namespaces",name:"mortgage-sb-123456789abcd",tags:$tags},
      {id:($prefix + "Microsoft.ServiceBus/namespaces/mortgage-sb-123456789abcd/queues/outbox-wakeups"),type:"Microsoft.ServiceBus/namespaces/queues",name:"mortgage-sb-123456789abcd/outbox-wakeups"},
      {id:($prefix + "Microsoft.ContainerRegistry/registries/registryname"),type:"Microsoft.ContainerRegistry/registries",name:"registryname",tags:$tags},
      {id:($prefix + "Microsoft.Network/virtualNetworks/mortgage-demo-env-vnet"),type:"Microsoft.Network/virtualNetworks",name:"mortgage-demo-env-vnet",tags:$tags},
      {id:($prefix + "Microsoft.Network/virtualNetworks/mortgage-demo-env-vnet/internal-services"),type:"Microsoft.Network/virtualNetworks/subnets",name:"mortgage-demo-env-vnet/internal-services"},
      {id:($prefix + "Microsoft.Network/privateDnsZones/privatelink.blob.core.windows.net"),type:"Microsoft.Network/privateDnsZones",name:"privatelink.blob.core.windows.net",tags:$tags},
      {id:($prefix + "Microsoft.Network/privateDnsZones/privatelink.database.windows.net"),type:"Microsoft.Network/privateDnsZones",name:"privatelink.database.windows.net",tags:$tags},
      {id:($prefix + "Microsoft.OperationalInsights/workspaces/mortgage-demo-env-logs"),type:"Microsoft.OperationalInsights/workspaces",name:"mortgage-demo-env-logs",tags:$tags}
    ]' > "$TEST_STATE/resources"
  # Verify the resulting state and ensure this regression scenario behaves as expected.
  jq -n '
    "/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.Network/" as $prefix |
    ["privatelink.blob.core.windows.net", "privatelink.database.windows.net"] |
    map({zone: ., name: "demo-vnet", id: ($prefix + "privateDnsZones/" + . + "/virtualNetworkLinks/demo-vnet"),
      virtualNetwork: {id: ($prefix + "virtualNetworks/mortgage-demo-env-vnet")}, registrationEnabled: false})
  ' > "$TEST_STATE/links"
}

# Successful cleanup retains only the four managed identities and removes staff callbacks.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Run the target shell workflow against the isolated test fixtures.
bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output"
grep -q 'resource delete .*Microsoft.Storage/storageAccounts/storageaccount' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e 'length == 4 and all(.[]; .type == "Microsoft.ManagedIdentity/userAssignedIdentities")' "$TEST_STATE/resources" >/dev/null
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '.web.redirectUris == ["https://localhost:7241/signin-oidc"] and .web.homePageUrl == "https://existing.example"' "$TEST_STATE/staff" >/dev/null
# Configure the test inputs or expected state for the scenario under test.
app_line="$(grep -n 'resource delete .*containerApps/mortgage-api' "$TEST_LOG" | cut -d: -f1)"
# Configure the test inputs or expected state for the scenario under test.
environment_line="$(grep -n 'resource delete .*managedEnvironments' "$TEST_LOG" | cut -d: -f1 | head -n 1)"
# Configure the test inputs or expected state for the scenario under test.
endpoint_line="$(grep -n 'resource delete .*privateEndpoints' "$TEST_LOG" | cut -d: -f1)"
# Configure the test inputs or expected state for the scenario under test.
network_line="$(grep -n 'resource delete .*virtualNetworks' "$TEST_LOG" | cut -d: -f1)"
# Configure the test inputs or expected state for the scenario under test.
link_line="$(grep -n 'network private-dns link vnet delete .*privatelink.blob.core.windows.net' "$TEST_LOG" | cut -d: -f1)"
# Configure the test inputs or expected state for the scenario under test.
sql_link_line="$(grep -n 'network private-dns link vnet delete .*privatelink.database.windows.net' "$TEST_LOG" | cut -d: -f1)"
# Configure the test inputs or expected state for the scenario under test.
dns_line="$(grep -n 'resource delete .*privateDnsZones/privatelink.blob.core.windows.net' "$TEST_LOG" | cut -d: -f1)"
# Check the expected outcome or safety condition for this regression scenario.
[[ "$app_line" -lt "$environment_line" && "$environment_line" -lt "$endpoint_line" &&
   # Set up or exercise the behavior covered by this regression test.
   "$endpoint_line" -lt "$link_line" && "$link_line" -lt "$network_line" &&
   # Set up or exercise the behavior covered by this regression test.
   "$sql_link_line" -lt "$network_line" && "$network_line" -lt "$dns_line" ]]
# Check the expected outcome or safety condition for this regression scenario.
[[ "$(grep -c 'resource delete .*managedEnvironments' "$TEST_LOG")" == 2 ]]
# Check the expected outcome or safety condition for this regression scenario.
[[ "$(jq length "$TEST_STATE/links")" == 0 ]]
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'monitor log-analytics workspace delete .* --force --yes' "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q 'resource delete .*userAssignedIdentities' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Deleted a retained identity." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Retain only the configured, owned public DNS zone, and refuse cleanup while
# it contains records that could dangle after the application is deleted.
reset_state
jq '. + [{id:"/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.Network/dnsZones/prototype.example",
  type:"Microsoft.Network/dnsZones",name:"prototype.example",
  tags:{application:"pd-mortgages-demo",managedBy:"prototype-dns","pd-owner":"mortgage-prototype"}}]' \
  "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
if bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
  echo "Expected an unconfigured public DNS zone to block cleanup." >&2
  exit 1
fi
jq 'map(if .name == "prototype.example" then del(.tags["pd-owner"]) else . end)' \
  "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
if PROTOTYPE_DNS_ZONE=prototype.example bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
  echo "Expected an unowned public DNS zone to block cleanup." >&2
  exit 1
fi
jq 'map(if .name == "prototype.example" then .tags["pd-owner"] = "mortgage-prototype" else . end)' \
  "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
if TEST_DNS_RECORDS=occupied PROTOTYPE_DNS_ZONE=prototype.example bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
  echo "Expected public DNS records to block cleanup." >&2
  exit 1
fi
if grep -Eq 'resource delete|rest --method patch' "$TEST_LOG"; then
  echo "Changed resources despite retained public DNS records." >&2
  exit 1
fi
PROTOTYPE_DNS_ZONE=prototype.example bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output"
jq -e 'any(.[]; .name == "prototype.example")' "$TEST_STATE/resources" >/dev/null
if grep -q 'resource delete .*dnsZones/prototype.example' "$TEST_LOG"; then
  echo "Deleted the retained public DNS zone." >&2
  exit 1
fi

# Cloudflare is checked even when no Azure public zone is present.
reset_state
if TEST_FAIL_DNS_CHECK=true PROTOTYPE_DNS_ZONE=prototype.example \
  bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
  echo "Accepted a failed Cloudflare preflight." >&2; exit 1
fi
if grep -Eq '^rest --method patch |^cloudflare cleanup|resource delete' "$TEST_LOG"; then
  echo "Changed callbacks, DNS or resources after failed Cloudflare preflight." >&2; exit 1
fi
PROTOTYPE_DNS_ZONE=prototype.example bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output"
grep -q '^cloudflare check-cleanup' "$TEST_LOG"
grep -q '^cloudflare cleanup' "$TEST_LOG"

# Owned records are removed before their app and custom callbacks are removed.
reset_state
jq '. + [{id:"/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.Network/dnsZones/prototype.example",
  type:"Microsoft.Network/dnsZones",name:"prototype.example",
  tags:{application:"pd-mortgages-demo",managedBy:"prototype-dns","pd-owner":"mortgage-prototype"}}]' \
  "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
jq '.web.redirectUris += ["https://staff.prototype.example/signin-oidc","https://staff.prototype.example/signout-callback-oidc"]' \
  "$TEST_STATE/staff" > "$TEST_STATE/staff.new"
mv "$TEST_STATE/staff.new" "$TEST_STATE/staff"
jq -n '
  "/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.Network/dnsZones/prototype.example" as $id |
  [{name:"@",type:"Microsoft.Network/dnsZones/NS"},{name:"@",type:"Microsoft.Network/dnsZones/SOA"},
   {id:($id + "/CNAME/staff"),name:"staff",type:"Microsoft.Network/dnsZones/CNAME",etag:"etag-1",
    metadata:{"pd-owner":"mortgage-prototype","pd-target":"staff-web","pd-value":"staff.example"},
    CNAMERecord:{cname:"staff.example"}}]' > "$TEST_STATE/dns"
if TEST_DNS_RECORDS=owned TEST_FAIL_GRAPH=true PROTOTYPE_DNS_ZONE=prototype.example \
  bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
  echo "Expected callback removal failure." >&2; exit 1
fi
if grep -q '^cloudflare cleanup' "$TEST_LOG"; then
  echo "Deleted DNS before callback validation completed." >&2; exit 1
fi
: > "$TEST_LOG"
TEST_DNS_RECORDS=owned PROTOTYPE_DNS_ZONE=prototype.example \
  bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output"
dns_delete_line="$(grep -n '^cloudflare cleanup' "$TEST_LOG" | cut -d: -f1)"
staff_delete_line="$(grep -n 'resource delete .*containerApps/staff-web' "$TEST_LOG" | cut -d: -f1)"
[[ "$dns_delete_line" -lt "$staff_delete_line" ]]
jq -e 'length == 2' "$TEST_STATE/dns" >/dev/null
jq -e '.web.redirectUris == ["https://localhost:7241/signin-oidc"]' "$TEST_STATE/staff" >/dev/null

# A missing staff app cannot be used to verify ownership of callbacks for removal.
reset_state
jq 'map(select(.name != "staff-web")) +
  [{id:"/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.Network/dnsZones/prototype.example",
    type:"Microsoft.Network/dnsZones",name:"prototype.example",
    tags:{application:"pd-mortgages-demo",managedBy:"prototype-dns","pd-owner":"mortgage-prototype"}}]' \
  "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
jq '.web.redirectUris += ["https://staff.prototype.example/signin-oidc"]' "$TEST_STATE/staff" > "$TEST_STATE/staff.new"
mv "$TEST_STATE/staff.new" "$TEST_STATE/staff"
if PROTOTYPE_DNS_ZONE=prototype.example bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
  echo "Accepted a remaining custom callback without the staff app." >&2; exit 1
fi
jq '.web.redirectUris |= map(select(. != "https://staff.prototype.example/signin-oidc"))' \
  "$TEST_STATE/staff" > "$TEST_STATE/staff.new"
mv "$TEST_STATE/staff.new" "$TEST_STATE/staff"
jq -n '
  "/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.Network/dnsZones/prototype.example" as $id |
  [{name:"@",type:"Microsoft.Network/dnsZones/NS"},{name:"@",type:"Microsoft.Network/dnsZones/SOA"},
   {id:($id + "/CNAME/staff"),name:"staff",type:"Microsoft.Network/dnsZones/CNAME",etag:"etag-1",
    metadata:{"pd-owner":"mortgage-prototype","pd-target":"staff-web","pd-value":"staff.example"},
    CNAMERecord:{cname:"staff.example"}}]' > "$TEST_STATE/dns"
if TEST_DNS_RECORDS=owned PROTOTYPE_DNS_ZONE=prototype.example bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
  echo "Accepted a remaining generated-host callback without the staff app." >&2; exit 1
fi
if grep -Eq '^rest --method (patch|delete) |resource delete' "$TEST_LOG"; then
  echo "Changed resources despite unverified staff callbacks." >&2; exit 1
fi
jq '.web.redirectUris |= map(select(startswith("https://staff.example/") | not))' \
  "$TEST_STATE/staff" > "$TEST_STATE/staff.new"
mv "$TEST_STATE/staff.new" "$TEST_STATE/staff"
TEST_DNS_RECORDS=owned PROTOTYPE_DNS_ZONE=prototype.example \
  bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output"
jq -e 'length == 2' "$TEST_STATE/dns" >/dev/null

# Training storage is deleted, but the AI account is retained for safe reuse.
reset_state
jq '
  "/subscriptions/subscription-id/resourceGroups/test-rg/providers/" as $prefix |
  {application:"pd-mortgages-demo",managedBy:"bicep"} as $tags |
  . + [
    {id:($prefix + "Microsoft.CognitiveServices/accounts/storageaccount-ai"),type:"Microsoft.CognitiveServices/accounts",name:"storageaccount-ai",tags:$tags},
    {id:($prefix + "Microsoft.Storage/storageAccounts/storageaccountz"),type:"Microsoft.Storage/storageAccounts",name:"storageaccountz",tags:$tags}
  ]' "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output"
jq -e 'any(.[]; .name == "storageaccount-ai") and all(.[]; .name != "storageaccountz")' "$TEST_STATE/resources" >/dev/null
grep -q 'resource delete .*storageAccounts/storageaccountz' "$TEST_LOG"
if grep -q 'resource delete .*CognitiveServices/accounts' "$TEST_LOG"; then
  echo "Deleted the retained Document Intelligence account." >&2
  exit 1
fi

# Resources under the pd-mortgage names are deleted, while the explicitly named AI account remains.
reset_state
jq '
  "/subscriptions/subscription-id/resourceGroups/test-rg/providers/" as $p |
  {application:"pd-mortgages-demo",managedBy:"bicep"} as $t |
  . + [
    {id:($p + "Microsoft.CognitiveServices/accounts/retained-ai"),type:"Microsoft.CognitiveServices/accounts",name:"retained-ai",tags:$t},
    {id:($p + "Microsoft.Storage/storageAccounts/training1234"),type:"Microsoft.Storage/storageAccounts",name:"training1234",tags:$t},
    {id:($p + "Microsoft.ServiceBus/namespaces/sb-pd-mortgage-prototype-1234"),type:"Microsoft.ServiceBus/namespaces",name:"sb-pd-mortgage-prototype-1234",tags:$t},
    {id:($p + "Microsoft.App/containerApps/ca-pd-mortgage-api"),type:"Microsoft.App/containerApps",name:"ca-pd-mortgage-api",tags:$t},
    {id:($p + "Microsoft.App/jobs/job-pd-mortgage-db-bootstrap"),type:"Microsoft.App/jobs",name:"job-pd-mortgage-db-bootstrap",tags:$t},
    {id:($p + "Microsoft.App/managedEnvironments/cae-pd-mortgage-prototype"),type:"Microsoft.App/managedEnvironments",name:"cae-pd-mortgage-prototype",tags:$t},
    {id:($p + "Microsoft.Network/privateEndpoints/pe-pd-mortgage-blob"),type:"Microsoft.Network/privateEndpoints",name:"pe-pd-mortgage-blob",tags:$t},
    {id:($p + "Microsoft.Network/virtualNetworks/vnet-pd-mortgage-prototype"),type:"Microsoft.Network/virtualNetworks",name:"vnet-pd-mortgage-prototype",tags:$t}
  ]' "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT=retained-ai AZURE_TRAINING_STORAGE_ACCOUNT=training1234 \
  AZURE_SERVICE_BUS_NAMESPACE=sb-pd-mortgage-prototype-1234 \
  bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output"
jq -e 'any(.[]; .name == "retained-ai") and all(.[]; .name != "training1234" and
  .name != "sb-pd-mortgage-prototype-1234" and .name != "ca-pd-mortgage-api" and
  .name != "job-pd-mortgage-db-bootstrap" and .name != "cae-pd-mortgage-prototype" and
  .name != "pe-pd-mortgage-blob" and .name != "vnet-pd-mortgage-prototype")' "$TEST_STATE/resources" >/dev/null

# New app stacks and endpoint NICs remain subject to exact ownership checks.
reset_state
jq 'map(if .name == "mortgage-api" then .name = "ca-pd-mortgage-api" |
  .id |= sub("/mortgage-api$"; "/ca-pd-mortgage-api")
  elif .name == "sql-server-private" then .name = "pe-pd-mortgage-sql" |
  .id |= sub("/sql-server-private$"; "/pe-pd-mortgage-sql") else . end) +
  [{id:"/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.Resources/deploymentStacks/pd-app-mortgage-api",
    type:"Microsoft.Resources/deploymentStacks",name:"pd-app-mortgage-api",
    tags:{"pd-owner":"mortgage-prototype","pd-target":"mortgage-api"}}]' \
  "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
TEST_RENAMED_STACK=true TEST_NIC_ENDPOINT=pe-pd-mortgage-sql \
  bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output"
grep -q 'resource delete .*privateEndpoints/pe-pd-mortgage-sql' "$TEST_LOG"
grep -q '^stack group delete .*pd-app-mortgage-api' "$TEST_LOG"

# Both publisher resources must be recognized, and an unrelated job must stop cleanup.
reset_state
jq '
  "/subscriptions/subscription-id/resourceGroups/test-rg/providers/" as $p |
  {application:"pd-mortgages-demo",managedBy:"bicep"} as $t |
  . + [
    {id:($p + "Microsoft.App/containerApps/ca-pd-mortgage-outbox-publisher"),type:"Microsoft.App/containerApps",name:"ca-pd-mortgage-outbox-publisher",tags:$t},
    {id:($p + "Microsoft.App/jobs/job-pd-mortgage-outbox-recovery"),type:"Microsoft.App/jobs",name:"job-pd-mortgage-outbox-recovery",tags:$t},
    {id:($p + "Microsoft.Resources/deploymentStacks/pd-app-outbox-publisher"),type:"Microsoft.Resources/deploymentStacks",name:"pd-app-outbox-publisher",tags:{"pd-owner":"mortgage-prototype","pd-target":"outbox-publisher"}}
  ]' "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
if TEST_RECOVERY_STACK=true TEST_FOREIGN_RECOVERY=true \
  bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
  echo "An unrelated recovery job in the publisher stack was accepted." >&2
  exit 1
fi
if grep -q '^resource delete \|^stack group delete ' "$TEST_LOG"; then
  echo "Cleanup started before rejecting the unrelated recovery job." >&2
  exit 1
fi
TEST_RECOVERY_STACK=true bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output"
grep -q 'resource delete .*jobs/job-pd-mortgage-outbox-recovery' "$TEST_LOG"
grep -q '^stack group delete .*pd-app-outbox-publisher' "$TEST_LOG"

# Only the explicitly configured, tagged demo vault is retained.
reset_state
jq '. + [{id:"/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.KeyVault/vaults/demovault",
  type:"Microsoft.KeyVault/vaults",name:"demovault",tags:{application:"pd-mortgages-demo",managedBy:"bicep"}},
  {id:"/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.KeyVault/vaults/demovault/secrets/resend-api-key",
  type:"Microsoft.KeyVault/vaults/secrets",name:"demovault/resend-api-key"}]' \
  "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
if bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
  echo "An unconfigured vault was accepted for deletion." >&2
  exit 1
fi
if grep -q '^resource delete ' "$TEST_LOG"; then
  echo "Cleanup deleted resources before rejecting an unconfigured vault." >&2
  exit 1
fi
RESEND_VAULT_NAME=demovault bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output"
if grep -q 'resource delete .*Microsoft.KeyVault/vaults/demovault' "$TEST_LOG"; then
  echo "Deleted the retained Resend vault." >&2
  exit 1
fi
jq -e 'any(.[]; .name == "demovault")' "$TEST_STATE/resources" >/dev/null
jq -e 'any(.[]; .name == "demovault/resend-api-key")' "$TEST_STATE/resources" >/dev/null

# Deployment stacks must be detached before their resources are deleted.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq '. + [{id:"/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.Resources/deploymentStacks/pd-foundation",
  type:"Microsoft.Resources/deploymentStacks",name:"pd-foundation",
  tags:{"pd-owner":"mortgage-prototype","pd-target":"foundation"}}]' "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
# Set up or clean the isolated resources required by this test scenario.
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
# Run the target shell workflow against the isolated test fixtures.
bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output"
# Configure the test inputs or expected state for the scenario under test.
detach_line="$(grep -n '^stack group delete ' "$TEST_LOG" | cut -d: -f1)"
# Configure the test inputs or expected state for the scenario under test.
delete_line="$(grep -n '^resource delete ' "$TEST_LOG" | head -n 1 | cut -d: -f1)"
# Check the expected outcome or safety condition for this regression scenario.
[[ "$detach_line" -lt "$delete_line" ]]
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e 'length == 4 and all(.[]; .type == "Microsoft.ManagedIdentity/userAssignedIdentities")' "$TEST_STATE/resources" >/dev/null

# Stack discovery must fail closed, and a stack left behind must prevent success.
reset_state
jq '. + [{id:"/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.Resources/deploymentStacks/pd-foundation",
  type:"Microsoft.Resources/deploymentStacks",name:"pd-foundation",
  tags:{"pd-owner":"mortgage-prototype","pd-target":"foundation"}}]' "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
if TEST_FAIL_STACK_LIST=true bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
  echo "Accepted a failed stack listing." >&2; exit 1
fi
if grep -Eq '^stack group delete |^resource delete |^rest --method patch ' "$TEST_LOG"; then
  echo "Changed resources after stack discovery failed." >&2; exit 1
fi
if TEST_RESOURCE_INCLUDES_STACKS=true TEST_DIFFERENT_STACK_TAGS=true \
  bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
  echo "Accepted inconsistent stack listings." >&2; exit 1
fi
if grep -Eq '^stack group delete |^resource delete |^rest --method patch ' "$TEST_LOG"; then
  echo "Changed resources despite inconsistent stack listings." >&2; exit 1
fi
if TEST_LEAVE_STACK=true bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
  echo "Reported success with a deployment stack remaining." >&2; exit 1
fi
grep -q 'Resources remain after cleanup' "$test_dir/output"
grep -q 'deploymentStacks/pd-foundation' "$test_dir/output"
TEST_RESOURCE_INCLUDES_STACKS=true bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output"
[[ "$(grep -c '^stack group delete .*pd-foundation' "$TEST_LOG")" == 2 ]]

# A stack in the dedicated listing is still subject to ownership validation.
reset_state
jq '. + [{id:"/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.Resources/deploymentStacks/foreign",
  type:"Microsoft.Resources/deploymentStacks",name:"foreign",tags:{}}]' "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
if bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
  echo "Accepted an unowned deployment stack." >&2; exit 1
fi
if grep -Eq '^stack group delete |^resource delete |^rest --method patch ' "$TEST_LOG"; then
  echo "Changed resources despite an unowned deployment stack." >&2; exit 1
fi

# Set up or exercise the behavior covered by this regression test.
reset_state
# Recognized child resources and retired app stacks may be removed with their parent prototype.
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq '. + [{id:"/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.Sql/servers/sql-server/databases/extra",
  type:"Microsoft.Sql/servers/databases",name:"sql-server/extra"}]' "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
# Set up or clean the isolated resources required by this test scenario.
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
# Run the target shell workflow against the isolated test fixtures.
bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e 'length == 4' "$TEST_STATE/resources" >/dev/null

# Repeated cleanup is idempotent and does not issue extra deletes.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq '. + [
  {id:"/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.Resources/deploymentStacks/pd-app-retired",
   type:"Microsoft.Resources/deploymentStacks",name:"pd-app-retired",tags:{"pd-owner":"mortgage-prototype","pd-target":"retired"}},
  {id:"/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.App/containerApps/retired",
   type:"Microsoft.App/containerApps",name:"retired",tags:{application:"pd-mortgages-demo",managedBy:"bicep"}}
]' "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
# Set up or clean the isolated resources required by this test scenario.
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
# Run the target shell workflow against the isolated test fixtures.
bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e 'length == 4' "$TEST_STATE/resources" >/dev/null

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Run the target shell workflow against the isolated test fixtures.
bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q 'resource delete' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "Repeated cleanup deleted resources." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Missing network resources and already-removed links are handled without deleting unrelated links.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq 'map(select(.name != "mortgage-demo-env-vnet" and .name != "mortgage-demo-env-vnet/internal-services"))' \
  "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
# Set up or clean the isolated resources required by this test scenario.
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq 'map(select(.zone != "privatelink.blob.core.windows.net"))' "$TEST_STATE/links" > "$TEST_STATE/links.new"
# Set up or clean the isolated resources required by this test scenario.
mv "$TEST_STATE/links.new" "$TEST_STATE/links"
# Run the target shell workflow against the isolated test fixtures.
bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q 'link vnet delete .*privatelink.blob.core.windows.net' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Attempted to delete an already removed DNS link." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'link vnet delete .*privatelink.database.windows.net' "$TEST_LOG"

# Validate DNS link name, VNet scope and registration mode before cleanup proceeds.
# Set up or exercise the behavior covered by this regression test.
for extra_link in extra wrong-vnet registration; do
  # Unknown resources, mismatched IDs or missing ownership tags stop cleanup before writes.
  # Set up or exercise the behavior covered by this regression test.
  reset_state
  case "$extra_link" in
    # Return the mock response for this test input and keep unexpected calls visible.
    extra)
      # Verify the test result before proceeding to later scenarios.
      jq '. + [.[0] | .name = "other" | .id |= sub("demo-vnet$"; "other")]' "$TEST_STATE/links" > "$TEST_STATE/links.new" ;;
    # Return the mock response for this test input and keep unexpected calls visible.
    wrong-vnet)
      # Verify the test result before proceeding to later scenarios.
      jq '.[0].virtualNetwork.id = "/subscriptions/elsewhere"' "$TEST_STATE/links" > "$TEST_STATE/links.new" ;;
    # Return the mock response for this test input and keep unexpected calls visible.
    registration)
      # Verify the test result before proceeding to later scenarios.
      jq '.[0].registrationEnabled = true' "$TEST_STATE/links" > "$TEST_STATE/links.new" ;;
  esac
  # Set up or clean the isolated resources required by this test scenario.
  mv "$TEST_STATE/links.new" "$TEST_STATE/links"
  # Run the target shell workflow against the isolated test fixtures.
  bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output"
  # Check the expected outcome or safety condition for this regression scenario.
  [[ "$(jq length "$TEST_STATE/links")" == 0 ]]
done

# Indexed callbacks cannot be safely edited and therefore block destructive cleanup.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq '.[0].id = "/subscriptions/elsewhere"' "$TEST_STATE/links" > "$TEST_STATE/links.new"
# Set up or clean the isolated resources required by this test scenario.
mv "$TEST_STATE/links.new" "$TEST_STATE/links"
# Check the expected outcome or safety condition for this regression scenario.
if bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected an out-of-scope DNS link to block cleanup." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -Eq 'resource delete|link vnet delete|rest --method patch' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Changed resources or callbacks despite an out-of-scope DNS link." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Set up or exercise the behavior covered by this regression test.
reset_state
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq '. + [{id:"/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.Compute/virtualMachines/other",type:"Microsoft.Compute/virtualMachines",name:"other"}]' \
  "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
# Set up or clean the isolated resources required by this test scenario.
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
# Check the expected outcome or safety condition for this regression scenario.
if bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected unknown resources to block cleanup." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'Unrecognized resources found; nothing has been deleted' "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
if grep -Eq 'resource delete|rest --method patch' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Changed resources or callbacks before unknown-resource check." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Set up or exercise the behavior covered by this regression test.
reset_state
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq 'map(if .name == "mortgage-api" then
  .id = "/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.Compute/virtualMachines/other" else . end)' \
  "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
# Set up or clean the isolated resources required by this test scenario.
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
# Check the expected outcome or safety condition for this regression scenario.
if bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected a mismatched resource ID to block cleanup." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -Eq 'resource delete|rest --method patch' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Changed resources or callbacks despite mismatched ID." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Set up or exercise the behavior covered by this regression test.
reset_state
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq 'map(if .name == "mortgage-api" then del(.tags) else . end)' \
  "$TEST_STATE/resources" > "$TEST_STATE/resources.new"
# Set up or clean the isolated resources required by this test scenario.
mv "$TEST_STATE/resources.new" "$TEST_STATE/resources"
# Check the expected outcome or safety condition for this regression scenario.
if bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected a missing prototype tag to block cleanup." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -Eq 'resource delete|rest --method patch' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Changed resources or callbacks despite missing tag." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Set up or exercise the behavior covered by this regression test.
reset_state
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq '.web.redirectUriSettings[0].index = 1' "$TEST_STATE/staff" > "$TEST_STATE/staff.new"
# Set up or clean the isolated resources required by this test scenario.
mv "$TEST_STATE/staff.new" "$TEST_STATE/staff"
# Check the expected outcome or safety condition for this regression scenario.
if bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected indexed redirect settings to block cleanup." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -Eq 'resource delete|rest --method patch' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Changed resources or callbacks despite indexed redirect settings." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Simulate partial failures and ensure the script never reports a false success.
# Set up or exercise the behavior covered by this regression test.
for failure in TEST_FOREIGN_NIC TEST_FAIL_GRAPH TEST_FAIL_DELETE TEST_FAIL_LINK_LIST TEST_FAIL_LINK_DELETE TEST_LEAVE_RESOURCE TEST_SUBSCRIPTION; do
  # Set up or exercise the behavior covered by this regression test.
  reset_state
  # Check the expected outcome or safety condition for this regression scenario.
  if [[ "$failure" == TEST_SUBSCRIPTION ]]; then
    # Configure the test inputs or expected state for the scenario under test.
    value=other-subscription
  # Set up or exercise the behavior covered by this regression test.
  else
    # Configure the test inputs or expected state for the scenario under test.
    value=true
  fi
  # Check the expected outcome or safety condition for this regression scenario.
  if env "$failure=$value" bash "$root/infra/deployment/delete-prototype.sh" > "$test_dir/output" 2>&1; then
    # Report the test result or a focused failure reason to the test runner.
    echo "Expected $failure to fail cleanup." >&2;
      # Fail this scenario immediately when its expected safety property is violated.
      exit 1
  fi
  # Check the expected outcome or safety condition for this regression scenario.
  if grep -q 'Recognized resources deleted' "$test_dir/output"; then
    # Report the test result or a focused failure reason to the test runner.
    echo "Reported success after $failure." >&2;
      # Fail this scenario immediately when its expected safety property is violated.
      exit 1
  fi
  # Check the expected outcome or safety condition for this regression scenario.
  if [[ "$failure" == TEST_FOREIGN_NIC || "$failure" == TEST_FAIL_GRAPH || "$failure" == TEST_FAIL_LINK_LIST || "$failure" == TEST_SUBSCRIPTION ]] && grep -q 'resource delete' "$TEST_LOG"; then
    # Report the test result or a focused failure reason to the test runner.
    echo "Deleted resources after $failure." >&2;
      # Fail this scenario immediately when its expected safety property is violated.
      exit 1
  fi
  # Check the expected outcome or safety condition for this regression scenario.
  if [[ "$failure" == TEST_FAIL_LINK_DELETE ]] && grep -Eq 'resource delete .*virtualNetworks|resource delete .*privateDnsZones' "$TEST_LOG"; then
    # Report the test result or a focused failure reason to the test runner.
    echo "Deleted network or DNS zone after DNS link deletion failed." >&2;
      # Fail this scenario immediately when its expected safety property is violated.
      exit 1
  fi
done
# Report the test result or a focused failure reason to the test runner.
echo "Prototype deletion mock tests passed."
