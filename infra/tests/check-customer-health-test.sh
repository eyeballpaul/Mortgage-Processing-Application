#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-health-test.XXXXXXXX")"
trap 'rm -f -- "$dir/az" "$dir/curl" "$dir/sleep" "$dir/log" "$dir/output" "$dir/summary" "$dir/count"; rmdir "$dir"' EXIT

cat > "$dir/az" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "az $*" >> "$TEST_LOG"
case "$*" in
  "account show --query id --output tsv") echo "${TEST_SUBSCRIPTION:-sub}" ;;
  "containerapp show --resource-group rg --name ca-pd-mortgage-customer-web --query "*" --output json")
    jq -n --arg host "${TEST_HOST:-ca-pd-mortgage-customer-web.demo.uksouth.azurecontainerapps.io}" \
      --arg id "${TEST_APP_ID:-/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/containerApps/ca-pd-mortgage-customer-web}" \
      --argjson external "${TEST_EXTERNAL:-true}" \
      --arg environment "${TEST_APP_ENV:-/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/managedEnvironments/cae-pd-mortgage-prototype}" '{
        id:$id,
        environmentId:$environment,external:$external,fqdn:$host
      }' ;;
  "containerapp env show --resource-group rg --name cae-pd-mortgage-prototype --query "*" --output json")
    if [[ "${TEST_FAIL_AZ:-false}" == true ]]; then exit 1; fi
    jq -n --arg domain "${TEST_DOMAIN:-demo.uksouth.azurecontainerapps.io}" '{
      id:"/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/managedEnvironments/cae-pd-mortgage-prototype",
      defaultDomain:$domain
    }' ;;
  *) echo "Unexpected Azure command: $*" >&2; exit 1 ;;
esac
MOCK
cat > "$dir/curl" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "curl $*" >> "$TEST_LOG"
[[ "$1" == --disable && "$*" == *"--config -"* && "$*" == *"--output /dev/null"* ]]
[[ "$*" != *"$OPERATOR_HEALTH_KEY"* ]]
config="$(cat)"
[[ "$config" == *"X-Operator-Key: $OPERATOR_HEALTH_KEY"* ]]
[[ "$config" == *"https://ca-pd-mortgage-customer-web.demo.uksouth.azurecontainerapps.io/health/deep"* ]]
count=0
if [[ -f "$TEST_DIR/count" ]]; then count="$(cat "$TEST_DIR/count")"; fi
count=$((count + 1))
echo "$count" > "$TEST_DIR/count"
status="$(printf '%s\n' "$TEST_CODES" | cut -d, -f"$count")"
if [[ -z "$status" ]]; then status=503; fi
printf '%s' "$status"
if [[ "$status" == 000 ]]; then exit 7; fi
MOCK
cat > "$dir/sleep" <<'MOCK'
#!/usr/bin/env bash
echo "sleep $*" >> "$TEST_LOG"
MOCK
chmod +x "$dir/az" "$dir/curl" "$dir/sleep"
export PATH="$dir:$PATH" TEST_LOG="$dir/log" TEST_DIR="$dir" \
  AZURE_SUBSCRIPTION_ID=sub AZURE_RESOURCE_GROUP=rg GITHUB_STEP_SUMMARY="$dir/summary" \
  OPERATOR_HEALTH_KEY=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef

reset_state() {
  : > "$dir/log"
  : > "$dir/summary"
  rm -f -- "$dir/count"
}
run() {
  local result=0
  bash "$root/infra/deployment/check-customer-health.sh" > "$dir/output" 2>&1 || result=$?
  if [[ "${#OPERATOR_HEALTH_KEY}" == 64 ]] &&
    grep -Fq "$OPERATOR_HEALTH_KEY" "$dir/log" "$dir/output" "$dir/summary"; then
    echo "The operator key was exposed in arguments or output." >&2
    exit 1
  fi
  return "$result"
}

reset_state
OPERATOR_HEALTH_KEY= run
grep -q 'Skipped' "$dir/summary"
[[ ! -s "$dir/log" ]]

reset_state
TEST_CODES=200 run
grep -q 'Passed' "$dir/summary"
[[ "$(cat "$dir/count")" == 1 ]]
reset_state
TEST_CODES=503,000,200 run
[[ "$(cat "$dir/count")" == 3 ]]
[[ "$(grep -c '^sleep 15$' "$dir/log")" == 2 ]]
grep -q 'Passed' "$dir/summary"

reset_state
if TEST_CODES=403 run; then echo "Invalid credentials should fail." >&2; exit 1; fi
[[ "$(cat "$dir/count")" == 1 ]]
grep -q 'HTTP 403' "$dir/summary"

reset_state
if TEST_CODES=503 run; then echo "Persistent unavailability should fail." >&2; exit 1; fi
[[ "$(cat "$dir/count")" == 16 ]]
grep -q 'not rolled back' "$dir/summary"

reset_state
if TEST_HOST=attacker.example TEST_CODES=200 run; then echo "Untrusted host was accepted." >&2; exit 1; fi
if grep -q '^curl ' "$dir/log"; then echo "Sent the key to an untrusted host." >&2; exit 1; fi

reset_state
if TEST_DOMAIN=attacker.example TEST_HOST=ca-pd-mortgage-customer-web.attacker.example TEST_CODES=200 run; then
  echo "Non-Azure environment domain was accepted." >&2
  exit 1
fi
if grep -q '^curl ' "$dir/log"; then echo "Sent the key to an untrusted domain." >&2; exit 1; fi

reset_state
if TEST_APP_ENV=/other TEST_CODES=200 run; then echo "Mismatched environment was accepted." >&2; exit 1; fi
if grep -q '^curl ' "$dir/log"; then echo "Sent the key to a mismatched environment." >&2; exit 1; fi

reset_state
if TEST_APP_ID=/other TEST_CODES=200 run; then echo "Mismatched app was accepted." >&2; exit 1; fi
if grep -q '^curl ' "$dir/log"; then echo "Sent the key to a mismatched app." >&2; exit 1; fi

reset_state
if TEST_EXTERNAL=false TEST_CODES=200 run; then echo "Private ingress was accepted." >&2; exit 1; fi
if grep -q '^curl ' "$dir/log"; then echo "Sent the key to a private app." >&2; exit 1; fi

reset_state
if TEST_SUBSCRIPTION=other TEST_CODES=200 run; then echo "Mismatched subscription was accepted." >&2; exit 1; fi
if grep -q '^curl ' "$dir/log"; then echo "Sent the key in the wrong subscription." >&2; exit 1; fi

reset_state
if TEST_FAIL_AZ=true TEST_CODES=200 run; then echo "Azure failure should fail the check." >&2; exit 1; fi
grep -q 'could not run' "$dir/summary"

reset_state
if OPERATOR_HEALTH_KEY=invalid TEST_CODES=200 run; then echo "Malformed key should fail." >&2; exit 1; fi
[[ ! -s "$dir/log" ]]
echo "Customer deep health check tests passed."
