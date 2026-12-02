#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-resend-test.XXXXXXXX")"
trap 'rm -f -- "$test_dir/az" "$test_dir/gh" "$test_dir/sleep" "$test_dir/log" "$test_dir/output" "$test_dir/state" "$test_dir/roles" "$test_dir/vars"; rmdir "$test_dir"' EXIT

cat > "$test_dir/az" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "az $*" >> "$TEST_LOG"
case "$*" in
  "account show --query id --output tsv") echo subscription ;;
  "account show --query tenantId --output tsv") echo tenant ;;
  "group show --name test-rg --query id --output tsv") echo /subscriptions/subscription/resourceGroups/test-rg ;;
  "identity show --resource-group test-rg --name mortgage-demo-env-notifications --query principalId --output tsv")
    echo 11111111-2222-3333-4444-555555555555 ;;
  "ad signed-in-user show --query id --output tsv") echo aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee ;;
  "resource list --resource-group test-rg --resource-type Microsoft.KeyVault/vaults --output json")
    if [[ -f "$TEST_DIR/state" ]]; then
      jq -n --arg tags "${TEST_BAD_TAGS:-false}" '[
        {name:"demovault",id:"/subscriptions/subscription/resourceGroups/test-rg/providers/Microsoft.KeyVault/vaults/demovault",
         tags:(if $tags == "true" then {} else {application:"pd-mortgages-demo",managedBy:"bicep"} end)}]'
    else echo '[]'; fi ;;
  "keyvault list-deleted --resource-type vault --output json")
    if [[ "${TEST_DELETED:-false}" == true ]]; then echo '[{"name":"demovault"}]'; else echo '[]'; fi ;;
  "deployment group create --resource-group test-rg --template-file infra/resend-vault.bicep --parameters vaultName=demovault --output none")
    touch "$TEST_DIR/state" ;;
  "keyvault show --name demovault --resource-group test-rg --output json")
    echo '{"id":"/subscriptions/subscription/resourceGroups/test-rg/providers/Microsoft.KeyVault/vaults/demovault","tags":{"application":"pd-mortgages-demo","managedBy":"bicep"},"properties":{"tenantId":"tenant","enableRbacAuthorization":true,"sku":{"name":"standard"}}}' ;;
  "role assignment list "*)
    if [[ -f "$TEST_DIR/roles" ]]; then cat "$TEST_DIR/roles"; else echo '[]'; fi ;;
  "role assignment create "*)
    principal="$5"; role="$9"; scope="${11}"
    jq --arg principal "$principal" --arg role "$role" --arg scope "$scope" \
      '. + [{principalId:$principal,scope:$scope,roleDefinitionId:("/roles/" + $role),condition:null}]' \
      "${TEST_DIR}/roles" > "${TEST_DIR}/vars"
    mv "$TEST_DIR/vars" "$TEST_DIR/roles" ;;
  "keyvault secret list --vault-name demovault --output json")
    if [[ "${TEST_SECRET_EXISTS:-false}" == true ]]; then
      echo '[{"id":"https://demovault.vault.azure.net/secrets/resend-api-key"}]'
    else echo '[]'; fi ;;
  "keyvault secret set --vault-name demovault --name resend-api-key --file "*" --output none")
    [[ "$(cat "$9")" == "re_test_key" ]]
    if [[ "$(uname -s)" == Darwin ]]; then
      [[ "$(stat -f %Lp "$9")" == 600 ]]
    else
      [[ "$(stat -c %a "$9")" == 600 ]]
    fi
    if [[ "${TEST_SECRET_FAIL:-false}" == true ]]; then exit 1; fi ;;
  *) echo "Unexpected Azure command: $*" >&2; exit 1 ;;
esac
MOCK

cat > "$test_dir/gh" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "gh $*" >> "$TEST_LOG"
case "$*" in
  "auth status --hostname github.com"|"repo view owner/repo --json nameWithOwner --jq .nameWithOwner") : ;;
  "variable list --repo owner/repo --json name,value")
    jq -n --arg vault "${TEST_EXISTING_NAME:-}" '[
      {name:"AZURE_SUBSCRIPTION_ID",value:"subscription"},
      {name:"AZURE_TENANT_ID",value:"tenant"},
      {name:"AZURE_RESOURCE_GROUP",value:"test-rg"}
    ] + (if $vault == "" then [] else [{name:"RESEND_VAULT_NAME",value:$vault}] end)' ;;
  "secret set RESEND_RECIPIENT --repo owner/repo") [[ "$(cat)" == demo@example.test ]] ;;
  "variable set "*)
    if [[ "${TEST_GH_FAIL:-false}" == true && "$3" == RESEND_FROM ]]; then exit 1; fi ;;
  *) echo "Unexpected GitHub command: $*" >&2; exit 1 ;;
esac
MOCK
cat > "$test_dir/sleep" <<'MOCK'
#!/usr/bin/env bash
exit 0
MOCK
chmod +x "$test_dir/az" "$test_dir/gh" "$test_dir/sleep"
export PATH="$test_dir:$PATH" TEST_LOG="$test_dir/log" TEST_DIR="$test_dir" TMPDIR="$test_dir"

reset_state() {
  rm -f -- "$test_dir/state"
  : > "$test_dir/log"
  echo '[]' > "$test_dir/roles"
}
inputs=$'owner/repo\ndemovault\ndemo@example.test\n\nyes\nre_test_key\n'
reset_state
printf '%s' "$inputs" | bash "$root/infra/setup-resend.sh" > "$test_dir/output"
grep -q '^az deployment group create ' "$test_dir/log"
[[ "$(grep -c '^az role assignment create ' "$test_dir/log")" == 2 ]]
grep -q '^gh variable set NOTIFICATIONS_MODE .* --body resend$' "$test_dir/log"
if grep -q 're_test_key\|demo@example.test' "$test_dir/log" "$test_dir/output"; then
  echo "Secret value leaked to output or command arguments." >&2
  exit 1
fi

# Reruns keep the existing key and assignments unless a replacement is explicitly requested.
: > "$test_dir/log"
printf 'owner/repo\ndemovault\ndemo@example.test\n\nyes\nno\n' |
  TEST_SECRET_EXISTS=true TEST_EXISTING_NAME=demovault bash "$root/infra/setup-resend.sh" > "$test_dir/output"
if grep -Eq '^az (deployment group create|role assignment create|keyvault secret set) ' "$test_dir/log"; then
  echo "Rerun unexpectedly changed the vault, roles or key." >&2
  cat "$test_dir/log" >&2
  exit 1
fi

reset_state
if printf '%s' "$inputs" | TEST_DELETED=true bash "$root/infra/setup-resend.sh" > "$test_dir/output" 2>&1; then
  echo "Soft-deleted vault should require explicit recovery." >&2
  exit 1
fi
if grep -Eq '^az (deployment group create|role assignment create) ' "$test_dir/log"; then
  echo "Soft-deleted vault triggered a mutation." >&2
  exit 1
fi

reset_state
touch "$test_dir/state"
if printf '%s' "$inputs" | TEST_BAD_TAGS=true bash "$root/infra/setup-resend.sh" > "$test_dir/output" 2>&1; then
  echo "Unrecognized vault should be rejected." >&2
  exit 1
fi
if grep -Eq '^az (deployment group create|role assignment create) ' "$test_dir/log"; then
  echo "Unrecognized vault triggered a mutation." >&2
  exit 1
fi

reset_state
if printf 'owner/repo\ndemovault\ndemo@example.test\n\nno\n' |
  bash "$root/infra/setup-resend.sh" > "$test_dir/output" 2>&1; then
  echo "Cancellation should stop setup." >&2
  exit 1
fi
if grep -Eq '^az (deployment group create|role assignment create) |^gh (variable set|secret set) ' "$test_dir/log"; then
  echo "Cancellation triggered a mutation." >&2
  exit 1
fi

reset_state
if printf '%s' "$inputs" | TEST_EXISTING_NAME=othervault bash "$root/infra/setup-resend.sh" > "$test_dir/output" 2>&1; then
  echo "Changing the configured vault should require review." >&2
  exit 1
fi
if grep -Eq '^az (deployment group create|role assignment create) |^gh (variable set|secret set) ' "$test_dir/log"; then
  echo "Vault mismatch triggered a mutation." >&2
  exit 1
fi

reset_state
if printf '%s' "$inputs" | TEST_GH_FAIL=true bash "$root/infra/setup-resend.sh" > "$test_dir/output" 2>&1; then
  echo "GitHub configuration failure should stop setup." >&2
  exit 1
fi
if grep -q '^gh variable set NOTIFICATIONS_MODE ' "$test_dir/log"; then
  echo "Sending mode was enabled despite a configuration failure." >&2
  exit 1
fi

reset_state
if printf '%s' "$inputs" | TEST_SECRET_FAIL=true bash "$root/infra/setup-resend.sh" > "$test_dir/output" 2>&1; then
  echo "Secret storage failure should stop setup." >&2
  exit 1
fi
if grep -Eq '^gh (variable set|secret set) ' "$test_dir/log"; then
  echo "GitHub settings changed after secret storage failed." >&2
  exit 1
fi
if [[ -n "$(find "$test_dir" -name 'mortgage-resend-key.*' -print)" ]]; then
  echo "Temporary key file was not removed after failure." >&2
  exit 1
fi
echo "Resend setup tests passed."
