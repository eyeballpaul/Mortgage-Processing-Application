#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-dns-test.XXXXXXXX")"
trap 'rm -f -- "$dir/az" "$dir/dig" "$dir/curl" "$dir/log" "$dir/zone" "$dir/records" "$dir/apps" "$dir/certs" "$dir/new" "$dir/output"; rmdir "$dir"' EXIT

cat > "$dir/dig" <<'MOCK'
#!/usr/bin/env bash
if [[ "$*" == *"+norecurse"* ]]; then
  echo ';; ->>HEADER<<- opcode: QUERY, status: NOERROR, id: 1'
  if [[ "${TEST_PARENT_DELEGATED:-false}" == true ]]; then echo 'prototype.example. 300 IN NS ns1.foreign.example.'; fi
elif [[ "$*" == *"NS example" ]]; then echo ns.parent.example.
elif [[ "${TEST_BAD_DELEGATION:-false}" == true ]]; then echo ns.foreign.example.
else printf '%s\n' ns1.azure.example. ns2.azure.example.; fi
MOCK
cat > "$dir/curl" <<'MOCK'
#!/usr/bin/env bash
[[ "${TEST_FAIL_HEALTH:-false}" != true ]]
MOCK
cat > "$dir/az" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$TEST_LOG"
group=/subscriptions/sub/resourceGroups/rg
zone_id="$group/providers/Microsoft.Network/dnsZones/prototype.example"
case "$*" in
  "account show --query id --output tsv") echo sub ;;
  "group show --name rg --query id --output tsv") echo "$group" ;;
  "network dns zone list --resource-group rg --output json")
    if [[ -s "$TEST_DIR/zone" ]]; then jq -c '[.]' "$TEST_DIR/zone"; else echo '[]'; fi ;;
  "network dns zone show --resource-group rg --name prototype.example --output json") cat "$TEST_DIR/zone" ;;
  "network dns record-set list --resource-group rg --zone-name prototype.example --output json") cat "$TEST_DIR/records" ;;
  "containerapp env show --resource-group rg --name mortgage-demo-env --output json")
    jq -cn --arg id "$group/providers/Microsoft.App/managedEnvironments/mortgage-demo-env" \
      --arg domain "${TEST_DEFAULT_DOMAIN:-env.azurecontainerapps.io}" '{id:$id,properties:{defaultDomain:$domain}}' ;;
  "containerapp env certificate list --name mortgage-demo-env --resource-group rg --managed-certificates-only --output json")
    cat "$TEST_DIR/certs" ;;
  "containerapp env certificate create "*)
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --certificate-name) cert_name="$2"; shift ;;
        --hostname) host="$2"; shift ;;
      esac
      shift
    done
    jq --arg name "$cert_name" --arg host "$host" --arg group "$group" '
      . + [{name:$name,id:($group + "/providers/Microsoft.App/managedEnvironments/mortgage-demo-env/managedCertificates/" + $name),
        properties:{subjectName:("CN=" + $host),provisioningState:"Succeeded"}}]
    ' "$TEST_DIR/certs" > "$TEST_DIR/new"
    mv "$TEST_DIR/new" "$TEST_DIR/certs"
    if [[ "${TEST_FAIL_CERT:-}" == "$host" ]]; then exit 1; fi ;;
  "containerapp show --resource-group rg --name "*" --output json")
    jq -ce --arg name "$6" '.[$name]' "$TEST_DIR/apps" ;;
  "containerapp hostname add "*|"containerapp hostname bind "*)
    operation="$3"; name="$5"; host="$9"
    if [[ "$operation" == add ]]; then
      jq --arg name "$name" --arg host "$host" '
        .[$name].properties.configuration.ingress.customDomains += [{name:$host,bindingType:"Disabled"}]
      ' "$TEST_DIR/apps" > "$TEST_DIR/new"
    else
      cert_id="$(jq -er --arg host "$host" '.[] | select((.properties.subjectName | ltrimstr("CN=")) == $host) | .id' "$TEST_DIR/certs")"
      [[ "$*" == *"--certificate $cert_id --output none" ]]
      jq --arg name "$name" --arg host "$host" --arg cert_id "$cert_id" '
        .[$name].properties.configuration.ingress.customDomains |= map(
          if .name == $host then .bindingType = "SniEnabled" | .certificateId = $cert_id else . end)
      ' "$TEST_DIR/apps" > "$TEST_DIR/new"
    fi
    mv "$TEST_DIR/new" "$TEST_DIR/apps" ;;
  "rest --method "*)
    method="$3"
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --url) url="$2"; shift ;;
        --body) body="$2"; shift ;;
        --headers) header="$2"; shift ;;
      esac
      shift
    done
    path="${url%%\?*}"
    if [[ "$path" == "https://management.azure.com$zone_id" ]]; then
      [[ "$method" == put && "$header" == 'If-None-Match=*' && ! -s "$TEST_DIR/zone" ]]
      jq -cn --arg id "$zone_id" --argjson body "$body" \
        '{id:$id,name:"prototype.example",tags:$body.tags,nameServers:["ns1.azure.example","ns2.azure.example"]}' > "$TEST_DIR/zone"
      exit 0
    fi
    name="${path##*/}"
    parent="${path%/*}"
    kind="${parent##*/}"
    record_id="$zone_id/$kind/$name"
    current="$(jq -c --arg id "$record_id" '[.[] | select((.id | ascii_downcase) == ($id | ascii_downcase))] | .[0] // null' "$TEST_DIR/records")"
    if [[ "$method" == put ]]; then
      if [[ "${TEST_FAIL_RECORD:-}" == "$name" ]]; then exit 1; fi
      if [[ "$current" == null ]]; then [[ "$header" == 'If-None-Match=*' ]]
      else [[ "$header" == "If-Match=$(jq -r '.etag' <<< "$current")" ]]; fi
      jq --arg id "$record_id" --arg name "$name" --arg kind "$kind" --argjson body "$body" '
        map(select((.id | ascii_downcase) != ($id | ascii_downcase))) +
        [{id:$id,name:$name,type:("Microsoft.Network/dnsZones/" + $kind),etag:"etag-1",
          metadata:$body.properties.metadata,CNAMERecord:$body.properties.CNAMERecord,
          TXTRecords:$body.properties.TXTRecords}]
      ' "$TEST_DIR/records" > "$TEST_DIR/new"
    else
      [[ "$method" == delete && "$current" != null && "$header" == "If-Match=$(jq -r '.etag' <<< "$current")" ]]
      jq --arg id "$record_id" 'map(select((.id | ascii_downcase) != ($id | ascii_downcase)))' \
        "$TEST_DIR/records" > "$TEST_DIR/new"
    fi
    mv "$TEST_DIR/new" "$TEST_DIR/records" ;;
  *) echo "Unexpected Azure command: $*" >&2; exit 1 ;;
esac
MOCK
chmod +x "$dir/az" "$dir/dig" "$dir/curl"
export PATH="$dir:$PATH" TEST_DIR="$dir" TEST_LOG="$dir/log"
export AZURE_SUBSCRIPTION_ID=sub AZURE_RESOURCE_GROUP=rg PROTOTYPE_DNS_ZONE=prototype.example
: > "$TEST_LOG"; : > "$dir/zone"
echo '[]' > "$dir/certs"
jq -n --arg group "/subscriptions/sub/resourceGroups/rg" '
  ["staff-web","mortgages-web"] | map(. as $name | {key:$name,value:{
    id:($group + "/providers/Microsoft.App/containerApps/" + $name),
    tags:{application:"pd-mortgages-demo",managedBy:"bicep"},
    properties:{environmentId:($group + "/providers/Microsoft.App/managedEnvironments/mortgage-demo-env"),
      customDomainVerificationId:"ABC123",configuration:{ingress:{external:true,
        fqdn:($name + ".env.azurecontainerapps.io"),customDomains:[]}}}}}) | from_entries
' > "$dir/apps"
jq -n --arg id "/subscriptions/sub/resourceGroups/rg/providers/Microsoft.Network/dnsZones/prototype.example" '
  ["NS","SOA"] | map({name:"@",type:("Microsoft.Network/dnsZones/" + .),id:($id + "/" + . + "/@")})
' > "$dir/records"

if TEST_PARENT_DELEGATED=true DNS_ACTION=setup bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Accepted a pre-existing parent delegation." >&2; exit 1
fi
DNS_ACTION=setup bash infra/deployment/prototype-dns.sh > "$dir/output"
grep -q ns1.azure.example "$dir/output"
DNS_ACTION=setup bash infra/deployment/prototype-dns.sh > "$dir/output"
[[ "$(grep -c '^rest --method put .*dnsZones/prototype.example?' "$TEST_LOG")" == 1 ]]
jq '.tags["pd-owner"] = "foreign"' "$dir/zone" > "$dir/new"
mv "$dir/new" "$dir/zone"
if DNS_ACTION=setup bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Accepted a foreign DNS zone." >&2; exit 1
fi
jq '.tags["pd-owner"] = "mortgage-prototype"' "$dir/zone" > "$dir/new"
mv "$dir/new" "$dir/zone"
if TEST_BAD_DELEGATION=true DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Accepted an incorrect DNS delegation." >&2; exit 1
fi
jq '."staff-web".properties.managedEnvironmentId = "/foreign/environment"' "$dir/apps" > "$dir/new"
mv "$dir/new" "$dir/apps"
if DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Accepted conflicting Container Apps environment IDs." >&2; exit 1
fi
jq 'del(."staff-web".properties.managedEnvironmentId) |
    ."staff-web".properties.configuration.ingress.fqdn = "staff-web.foreign.azurecontainerapps.io"' "$dir/apps" > "$dir/new"
mv "$dir/new" "$dir/apps"
if DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Accepted a hostname outside the verified Container Apps environment." >&2; exit 1
fi
jq '."staff-web".properties.configuration.ingress.fqdn = "staff-web.env.azurecontainerapps.io" |
    ."staff-web".properties.managedEnvironmentId = ."staff-web".properties.environmentId |
    del(."staff-web".properties.environmentId)' "$dir/apps" > "$dir/new"
mv "$dir/new" "$dir/apps"
if TEST_FAIL_RECORD=apply DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Expected a simulated record creation failure." >&2; exit 1
fi
if TEST_FAIL_CERT=apply.prototype.example DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Expected a simulated certificate creation failure." >&2; exit 1
fi
DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1 || { cat "$dir/output" >&2; exit 1; }
jq -e 'length == 6 and ([.[] | select(.metadata["pd-owner"] == "mortgage-prototype")] | length == 4)' "$dir/records" >/dev/null
DNS_ACTION=check bash infra/deployment/prototype-dns.sh > "$dir/output"
jq -e 'length == 2 and all(.[]; .name | test("^pd-(staff|apply)-[0-9a-f]{20}$"))' "$dir/certs" >/dev/null
[[ "$(grep -c '^containerapp env certificate create ' "$TEST_LOG")" == 2 ]]
if TEST_FAIL_HEALTH=true DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Accepted a failed HTTPS readiness check." >&2; exit 1
fi
staff_cert="$(jq -er '.[] | select((.properties.subjectName | ltrimstr("CN=")) == "staff.prototype.example") | .id' "$dir/certs")"
jq '."staff-web".properties.configuration.ingress.customDomains[0].bindingType = "Disabled" |
    del(."staff-web".properties.configuration.ingress.customDomains[0].certificateId)' "$dir/apps" > "$dir/new"
mv "$dir/new" "$dir/apps"
jq 'map(if (.properties.subjectName | ltrimstr("CN=")) == "staff.prototype.example" then .name = "foreign" else . end)' "$dir/certs" > "$dir/new"
mv "$dir/new" "$dir/certs"
if DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Accepted an unowned managed certificate for the hostname." >&2; exit 1
fi
jq 'map(if .name == "foreign" then .name = (.id | split("/") | last) else . end)' "$dir/certs" > "$dir/new"
mv "$dir/new" "$dir/certs"
jq --arg cert "$staff_cert" '."staff-web".properties.configuration.ingress.customDomains[0] |=
    (.bindingType = "SniEnabled" | .certificateId = $cert)' "$dir/apps" > "$dir/new"
mv "$dir/new" "$dir/apps"
jq '."staff-web".properties.configuration.ingress.customDomains[0].certificateId = "/foreign/certificate"' "$dir/apps" > "$dir/new"
mv "$dir/new" "$dir/apps"
if DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Accepted a foreign certificate binding." >&2; exit 1
fi
jq --arg cert "$staff_cert" '."staff-web".properties.configuration.ingress.customDomains[0].certificateId = $cert' "$dir/apps" > "$dir/new"
mv "$dir/new" "$dir/apps"
before="$(grep -c '^rest --method put ' "$TEST_LOG")"
DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output"
[[ "$(grep -c '^rest --method put ' "$TEST_LOG")" == "$before" ]]
jq '."staff-web".properties.configuration.ingress.fqdn = "staff-web.new.azurecontainerapps.io" |
    ."mortgages-web".properties.configuration.ingress.fqdn = "mortgages-web.new.azurecontainerapps.io"' "$dir/apps" > "$dir/new"
mv "$dir/new" "$dir/apps"
TEST_DEFAULT_DOMAIN=new.azurecontainerapps.io DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output"
jq -e 'any(.[]; .name == "staff" and .CNAMERecord.cname == "staff-web.new.azurecontainerapps.io")' "$dir/records" >/dev/null
grep -q 'If-Match=etag-1' "$TEST_LOG"

jq 'map(if .name == "staff" then .CNAMERecord.cname = "foreign.example" else . end)' "$dir/records" > "$dir/new"
mv "$dir/new" "$dir/records"
if DNS_ACTION=cleanup bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Accepted a changed DNS record." >&2; exit 1
fi
if grep -q '^rest --method delete ' "$TEST_LOG"; then
  echo "Deleted records despite a conflict." >&2; exit 1
fi
jq 'map(if .name == "staff" then .CNAMERecord.cname = .metadata["pd-value"] else . end)' "$dir/records" > "$dir/new"
mv "$dir/new" "$dir/records"
DNS_ACTION=cleanup bash infra/deployment/prototype-dns.sh > "$dir/output"
jq -e 'length == 2 and all(.[]; .name == "@")' "$dir/records" >/dev/null
[[ -s "$dir/zone" ]]
echo "Prototype DNS tests passed."
