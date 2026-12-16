#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-dns-test.XXXXXXXX")"
trap 'rm -f -- "$dir/az" "$dir/dig" "$dir/curl" "$dir/python3" "$dir/sleep" "$dir/log" "$dir/zone" "$dir/records" "$dir/apps" "$dir/certs" "$dir/new" "$dir/output"; rmdir "$dir"' EXIT

cat > "$dir/dig" <<'MOCK'
#!/usr/bin/env bash
name="${@: -1}"
if [[ "${TEST_NO_PROPAGATION:-false}" == true ]]; then exit 0; fi
if [[ "$*" == *"CNAME "* ]]; then
  label="${name%%.*}"
  jq -r --arg label "$label" '.[] | select(.name == $label) | .CNAMERecord.cname // empty' "$TEST_DIR/records"
elif [[ "$*" == *"TXT "* ]]; then
  label="${name%.prototype.example}"
  jq -r --arg label "$label" '.[] | select(.name == $label) | .TXTRecords[]?.value[]? | "\"" + . + "\""' "$TEST_DIR/records"
fi
MOCK
cat > "$dir/curl" <<'MOCK'
#!/usr/bin/env bash
[[ "${TEST_FAIL_HEALTH:-false}" != true ]]
MOCK
cat > "$dir/sleep" <<'MOCK'
#!/usr/bin/env bash
exit 0
MOCK
cat > "$dir/python3" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1" == infra/deployment/cloudflare_dns.py ]]
action="$2"
if [[ "$action" == check && "${TEST_BAD_DELEGATION:-false}" == true ]]; then exit 1; fi
if ! jq -e 'all(.[]; .name == "@" or
  (.metadata["pd-owner"] == "mortgage-prototype" and
    (if .CNAMERecord != null then .CNAMERecord.cname == .metadata["pd-value"]
     else [.TXTRecords[]?.value[]?] == [.metadata["pd-value"]] end)))' "$TEST_DIR/records" >/dev/null; then
  exit 1
fi
case "$action" in
  check|check-cleanup) ;;
  staff-target) jq -r '.[] | select(.name == "staff") | .CNAMERecord.cname' "$TEST_DIR/records" ;;
  put)
    name="$3"; kind="$4"; value="$5"
    if [[ "${TEST_FAIL_RECORD:-}" == "$name" ]]; then exit 1; fi
    existing="$(jq -r --arg name "$name" '.[] | select(.name == $name) | .metadata["pd-value"]' "$TEST_DIR/records")"
    if [[ "$existing" == "$value" ]]; then exit 0; fi
    echo "cloudflare put $name $kind" >> "$TEST_LOG"
    if [[ "$name" == *staff ]]; then app=staff-web; else app=mortgages-web; fi
    jq --arg name "$name" --arg kind "$kind" --arg value "$value" --arg app "$app" '
      map(select(.name != $name)) +
      [{name:$name,metadata:{"pd-owner":"mortgage-prototype","pd-target":$app,"pd-value":$value},
        CNAMERecord:(if $kind == "CNAME" then {cname:$value} else null end),
        TXTRecords:(if $kind == "TXT" then [{value:[$value]}] else null end)}]
    ' "$TEST_DIR/records" > "$TEST_DIR/new"
    mv "$TEST_DIR/new" "$TEST_DIR/records" ;;
  cleanup)
    echo "cloudflare cleanup" >> "$TEST_LOG"
    jq 'map(select(.name == "@"))' "$TEST_DIR/records" > "$TEST_DIR/new"
    mv "$TEST_DIR/new" "$TEST_DIR/records" ;;
  *) exit 1 ;;
esac
MOCK
cat > "$dir/az" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$TEST_LOG"
group=/subscriptions/sub/resourceGroups/rg
case "$*" in
  "account show --query id --output tsv") echo sub ;;
  "group show --name rg --query id --output tsv") echo "$group" ;;
  "containerapp env show --resource-group rg --name cae-pd-mortgage-prototype --output json")
    jq -cn --arg id "$group/providers/Microsoft.App/managedEnvironments/cae-pd-mortgage-prototype" \
      --arg domain "${TEST_DEFAULT_DOMAIN:-env.azurecontainerapps.io}" '{id:$id,properties:{defaultDomain:$domain}}' ;;
  "containerapp env certificate list --name cae-pd-mortgage-prototype --resource-group rg --managed-certificates-only --output json")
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
      . + [{name:$name,id:($group + "/providers/Microsoft.App/managedEnvironments/cae-pd-mortgage-prototype/managedCertificates/" + $name),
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
  *) echo "Unexpected Azure command: $*" >&2; exit 1 ;;
esac
MOCK
chmod +x "$dir/az" "$dir/dig" "$dir/curl" "$dir/python3" "$dir/sleep"
export PATH="$dir:$PATH" TEST_DIR="$dir" TEST_LOG="$dir/log"
export AZURE_SUBSCRIPTION_ID=sub AZURE_RESOURCE_GROUP=rg PROTOTYPE_DNS_ZONE=prototype.example
: > "$TEST_LOG"; : > "$dir/zone"
echo '[]' > "$dir/certs"
jq -n --arg group "/subscriptions/sub/resourceGroups/rg" '
  ["ca-pd-mortgage-staff-web","ca-pd-mortgage-customer-web"] | map(. as $name | {key:$name,value:{
    id:($group + "/providers/Microsoft.App/containerApps/" + $name),
    tags:{application:"pd-mortgages-demo",managedBy:"bicep"},
    properties:{environmentId:($group + "/providers/Microsoft.App/managedEnvironments/cae-pd-mortgage-prototype"),
      customDomainVerificationId:"ABC123",configuration:{ingress:{external:true,
        fqdn:($name + ".env.azurecontainerapps.io"),customDomains:[]}}}}}) | from_entries
' > "$dir/apps"
jq -n --arg id "/subscriptions/sub/resourceGroups/rg/providers/Microsoft.Network/dnsZones/prototype.example" '
  ["NS","SOA"] | map({name:"@",type:("Microsoft.Network/dnsZones/" + .),id:($id + "/" + . + "/@")})
' > "$dir/records"

DNS_ACTION=setup bash infra/deployment/prototype-dns.sh > "$dir/output"
grep -q 'Cloudflare zone and public delegation verified' "$dir/output"
if TEST_BAD_DELEGATION=true DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Accepted an incorrect DNS delegation." >&2; exit 1
fi
jq '."ca-pd-mortgage-staff-web".properties.managedEnvironmentId = "/foreign/environment"' "$dir/apps" > "$dir/new"
mv "$dir/new" "$dir/apps"
if DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Accepted conflicting Container Apps environment IDs." >&2; exit 1
fi
jq 'del(."ca-pd-mortgage-staff-web".properties.managedEnvironmentId) |
    ."ca-pd-mortgage-staff-web".properties.configuration.ingress.fqdn = "ca-pd-mortgage-staff-web.foreign.azurecontainerapps.io"' "$dir/apps" > "$dir/new"
mv "$dir/new" "$dir/apps"
if DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Accepted a hostname outside the verified Container Apps environment." >&2; exit 1
fi
jq '."ca-pd-mortgage-staff-web".properties.configuration.ingress.fqdn = "ca-pd-mortgage-staff-web.env.azurecontainerapps.io" |
    ."ca-pd-mortgage-staff-web".properties.managedEnvironmentId = ."ca-pd-mortgage-staff-web".properties.environmentId |
    del(."ca-pd-mortgage-staff-web".properties.environmentId)' "$dir/apps" > "$dir/new"
mv "$dir/new" "$dir/apps"
if TEST_NO_PROPAGATION=true DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Accepted DNS records that have not propagated." >&2; exit 1
fi
grep -q 'have not propagated' "$dir/output"
if grep -q '^containerapp hostname add ' "$TEST_LOG"; then
  echo "Bound a hostname before DNS propagation." >&2; exit 1
fi
if TEST_FAIL_RECORD=apply DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Expected a simulated record creation failure." >&2; exit 1
fi
if TEST_FAIL_CERT=apply.prototype.example DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Expected a simulated certificate creation failure." >&2; exit 1
fi
DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1 || { cat "$dir/output" >&2; exit 1; }
jq -e 'length == 6 and ([.[] | select(.metadata["pd-owner"] == "mortgage-prototype")] | length == 4)' "$dir/records" >/dev/null
DNS_ACTION=check bash infra/deployment/prototype-dns.sh > "$dir/output"
jq -e 'length == 2 and all(.[]; .name | test("^cert-pd-mortgage-(staff|apply)-[0-9a-f]{20}$"))' "$dir/certs" >/dev/null
[[ "$(grep -c '^containerapp env certificate create ' "$TEST_LOG")" == 2 ]]
if TEST_FAIL_HEALTH=true DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Accepted a failed HTTPS readiness check." >&2; exit 1
fi
staff_cert="$(jq -er '.[] | select((.properties.subjectName | ltrimstr("CN=")) == "staff.prototype.example") | .id' "$dir/certs")"
jq '."ca-pd-mortgage-staff-web".properties.configuration.ingress.customDomains[0].bindingType = "Disabled" |
    del(."ca-pd-mortgage-staff-web".properties.configuration.ingress.customDomains[0].certificateId)' "$dir/apps" > "$dir/new"
mv "$dir/new" "$dir/apps"
jq 'map(if (.properties.subjectName | ltrimstr("CN=")) == "staff.prototype.example" then .name = "foreign" else . end)' "$dir/certs" > "$dir/new"
mv "$dir/new" "$dir/certs"
if DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Accepted an unowned managed certificate for the hostname." >&2; exit 1
fi
jq 'map(if .name == "foreign" then .name = (.id | split("/") | last) else . end)' "$dir/certs" > "$dir/new"
mv "$dir/new" "$dir/certs"
jq --arg cert "$staff_cert" '."ca-pd-mortgage-staff-web".properties.configuration.ingress.customDomains[0] |=
    (.bindingType = "SniEnabled" | .certificateId = $cert)' "$dir/apps" > "$dir/new"
mv "$dir/new" "$dir/apps"
jq '."ca-pd-mortgage-staff-web".properties.configuration.ingress.customDomains[0].certificateId = "/foreign/certificate"' "$dir/apps" > "$dir/new"
mv "$dir/new" "$dir/apps"
if DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Accepted a foreign certificate binding." >&2; exit 1
fi
jq --arg cert "$staff_cert" '."ca-pd-mortgage-staff-web".properties.configuration.ingress.customDomains[0].certificateId = $cert' "$dir/apps" > "$dir/new"
mv "$dir/new" "$dir/apps"
before="$(grep -c '^cloudflare put ' "$TEST_LOG")"
DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output"
[[ "$(grep -c '^cloudflare put ' "$TEST_LOG")" == "$before" ]]
jq '."ca-pd-mortgage-staff-web".properties.configuration.ingress.fqdn = "ca-pd-mortgage-staff-web.new.azurecontainerapps.io" |
    ."ca-pd-mortgage-customer-web".properties.configuration.ingress.fqdn = "ca-pd-mortgage-customer-web.new.azurecontainerapps.io"' "$dir/apps" > "$dir/new"
mv "$dir/new" "$dir/apps"
TEST_DEFAULT_DOMAIN=new.azurecontainerapps.io DNS_ACTION=bind bash infra/deployment/prototype-dns.sh > "$dir/output"
jq -e 'any(.[]; .name == "staff" and .CNAMERecord.cname == "ca-pd-mortgage-staff-web.new.azurecontainerapps.io")' "$dir/records" >/dev/null
grep -q '^cloudflare put staff CNAME' "$TEST_LOG"

jq 'map(if .name == "staff" then .CNAMERecord.cname = "foreign.example" else . end)' "$dir/records" > "$dir/new"
mv "$dir/new" "$dir/records"
if DNS_ACTION=cleanup bash infra/deployment/prototype-dns.sh > "$dir/output" 2>&1; then
  echo "Accepted a changed DNS record." >&2; exit 1
fi
if grep -q '^cloudflare cleanup' "$TEST_LOG"; then
  echo "Deleted records despite a conflict." >&2; exit 1
fi
jq 'map(if .name == "staff" then .CNAMERecord.cname = .metadata["pd-value"] else . end)' "$dir/records" > "$dir/new"
mv "$dir/new" "$dir/records"
DNS_ACTION=cleanup bash infra/deployment/prototype-dns.sh > "$dir/output"
jq -e 'length == 2 and all(.[]; .name == "@")' "$dir/records" >/dev/null
echo "Prototype DNS tests passed."
