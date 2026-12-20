#!/usr/bin/env bash
# Set up or exercise the behavior covered by this regression test.
set -euo pipefail
# Ensure deployment RBAC is least-privilege, idempotent and confirmation-gated.

# Configure the test inputs or expected state for the scenario under test.
root="$(cd "$(dirname "$0")/../.." && pwd)"
# Configure the test inputs or expected state for the scenario under test.
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-group-permissions-test.XXXXXXXX")"
# Set up or clean the isolated resources required by this test scenario.
trap 'rm -f -- "$test_dir/az" "$test_dir/log" "$test_dir/assignments" "$test_dir/output"; rmdir "$test_dir"' EXIT

# Prepare the fixture or captured output used by the following regression checks.
cat > "$test_dir/az" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$TEST_LOG"
case "$*" in
  "account show --query id --output tsv") echo subscription-id ;;
  "account show --query tenantId --output tsv") echo tenant-id ;;
  "group show --name test-rg --query id --output tsv") echo /subscriptions/subscription-id/resourceGroups/test-rg ;;
  "ad sp show --id github-client --query id --output tsv") echo 11111111-2222-3333-4444-555555555555 ;;
  "cognitiveservices account list --resource-group test-rg --output json") echo '[{"name":"teststorage-ai"}]' ;;
  "cognitiveservices account show --resource-group test-rg --name teststorage-ai --output json")
    echo '{"id":"/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.CognitiveServices/accounts/teststorage-ai","kind":"FormRecognizer","sku":{"name":"F0"},"tags":{"application":"pd-mortgages-demo","managedBy":"bicep"},"properties":{"disableLocalAuth":true},"identity":{"principalId":"66666666-2222-3333-4444-555555555555"}}' ;;
  "identity show --name mortgage-demo-env-pull --resource-group test-rg --query principalId --output tsv") echo 22222222-2222-3333-4444-555555555555 ;;
  "identity show --name mortgage-demo-env-mortgages --resource-group test-rg --query principalId --output tsv") echo 33333333-2222-3333-4444-555555555555 ;;
  "identity show --name mortgage-demo-env-customer-sessions --resource-group test-rg --query principalId --output tsv") echo 44444444-2222-3333-4444-555555555555 ;;
  "identity show --name mortgage-demo-env-staff --resource-group test-rg --query principalId --output tsv") echo 55555555-2222-3333-4444-555555555555 ;;
  "identity show --name mortgage-demo-env-outbox-publisher --resource-group test-rg --query principalId --output tsv") echo 77777777-2222-3333-4444-555555555555 ;;
  "identity show --name mortgage-demo-env-notifications --resource-group test-rg --query principalId --output tsv") echo 88888888-2222-3333-4444-555555555555 ;;
  "identity show --name mortgage-demo-env-notifications-scaler --resource-group test-rg --query principalId --output tsv") echo 99999999-2222-3333-4444-555555555555 ;;
  "identity list --resource-group test-rg --output json")
    echo '[{"name":"mortgage-demo-env-outbox-publisher"},{"name":"mortgage-demo-env-notifications"},{"name":"mortgage-demo-env-notifications-scaler"}]' ;;
  "role definition list --name "*" --output json")
    role="${5}"
    case "$role" in
      "AcrPush") id=aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa ;;
      "AcrPull") id=bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb ;;
      "Storage Blob Data Contributor") id=cccccccc-cccc-cccc-cccc-cccccccccccc ;;
      "Azure Service Bus Data Sender") id=69a216fc-b8fb-44d8-bc22-1f3c2cd27a39 ;;
      "Azure Service Bus Data Receiver") id=4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0 ;;
      "Storage Blob Data Reader") id=ffffffff-ffff-ffff-ffff-ffffffffffff ;;
      "Cognitive Services User") id=99999999-9999-9999-9999-999999999999 ;;
      *) echo "Unexpected role $role" >&2; exit 1 ;;
    esac
    jq -n --arg name "$role" --arg id "$id" '[{roleName:$name,name:$id}]' ;;
  "role assignment list --assignee-object-id "*" --scope "*" --output json")
    cat "$TEST_DIR/assignments" ;;
  "role assignment create "*)
    if [[ "${TEST_FAIL_CREATE:-false}" == true ]]; then exit 1; fi
    condition="" role="" scope=""
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --condition) condition="$2"; shift ;;
        --role) role="$2"; shift ;;
        --scope) scope="$2"; shift ;;
      esac
      shift
    done
    jq --arg condition "$condition" --arg scope "$scope" --arg role "$role" \
      '. + [{id:"/assignment",principalId:"11111111-2222-3333-4444-555555555555",scope:$scope,roleDefinitionName:"Role Based Access Control Administrator",roleDefinitionId:("/roles/" + $role),condition:$condition,conditionVersion:"2.0"}]' \
      "$TEST_DIR/assignments" > "$TEST_DIR/assignments.new"
    mv "$TEST_DIR/assignments.new" "$TEST_DIR/assignments" ;;
  "role assignment update "*)
    if [[ -f "$5" ]]; then updated="$(cat "$5")"; else updated="$5"; fi
    jq --argjson updated "$updated" 'map(if .id == $updated.id then $updated else . end)' \
      "$TEST_DIR/assignments" > "$TEST_DIR/assignments.new"
    mv "$TEST_DIR/assignments.new" "$TEST_DIR/assignments" ;;
  *) echo "Unexpected az invocation: $*" >&2; exit 1 ;;
esac
MOCK
# Set up or clean the isolated resources required by this test scenario.
chmod +x "$test_dir/az"
# Configure the test inputs or expected state for the scenario under test.
export PATH="$test_dir:$PATH" TEST_LOG="$test_dir/log" TEST_DIR="$test_dir" \
  AZURE_RESOURCE_GROUP=test-rg AZURE_CLIENT_ID=github-client AZURE_STORAGE_ACCOUNT=teststorage

# Restore empty role assignments before each permission-management case.
# Set up or exercise the behavior covered by this regression test.
reset_state() {
  # Set up or exercise the behavior covered by this regression test.
  : > "$TEST_LOG"
  # Prepare the fixture or captured output used by the following regression checks.
  cat > "$TEST_DIR/assignments" <<'JSON'
[{"principalId":"11111111-2222-3333-4444-555555555555","scope":"/subscriptions/subscription-id/resourceGroups/test-rg","roleDefinitionName":"Contributor","roleDefinitionId":"/roles/contributor","condition":null}]
JSON
}

# Create the expected conditioned role once, then accept the same condition on rerun.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Prepare the fixture or captured output used by the following regression checks.
printf 'yes\n' | bash "$root/infra/setup-deployment-permissions.sh" > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e 'any(.[]; .roleDefinitionName == "Role Based Access Control Administrator" and
  .conditionVersion == "2.0" and
  (.condition | contains("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa") and
    contains("4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0") and
    contains("11111111-2222-3333-4444-555555555555") and
    contains("55555555-2222-3333-4444-555555555555") and
    contains("66666666-2222-3333-4444-555555555555") and
    contains("ffffffff-ffff-ffff-ffff-ffffffffffff") and
    contains("99999999-9999-9999-9999-999999999999") and
    contains("@Request[Microsoft.Authorization/roleAssignments:PrincipalId]") and
    contains("@Resource[Microsoft.Authorization/roleAssignments:PrincipalId]")))' "$TEST_DIR/assignments" >/dev/null
# Check the expected outcome or safety condition for this regression scenario.
[[ "$(grep -c '^role assignment create ' "$TEST_LOG")" == 1 ]]

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Prepare the fixture or captured output used by the following regression checks.
printf 'yes\n' | bash "$root/infra/setup-deployment-permissions.sh" > "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
[[ "$(grep -c '^role assignment create ' "$TEST_LOG" || true)" == 0 ]]

# Extend a condition that lacks the Document Intelligence grants, preserving the assignment identity.
jq 'map(if .id == "/assignment" then .condition |= (sub("\\) OR \\(\\(\\(ActionMatches.*$"; "") | ltrimstr("(")) else . end)' \
  "$TEST_DIR/assignments" > "$TEST_DIR/assignments.new"
mv "$TEST_DIR/assignments.new" "$TEST_DIR/assignments"
: > "$TEST_LOG"
printf 'yes\n' | bash "$root/infra/setup-deployment-permissions.sh" > "$test_dir/output"
grep -q '^role assignment update ' "$TEST_LOG"
jq -e 'any(.[]; .id == "/assignment" and (.condition | contains("66666666-2222-3333-4444-555555555555")))' \
  "$TEST_DIR/assignments" >/dev/null

# Upgrade an installation that already has the notification extension.
jq 'map(if .id == "/assignment" then .condition |= (sub("\\) OR \\(\\(\\(ActionMatches.*$"; "") | ltrimstr("(")) else . end)' \
  "$TEST_DIR/assignments" > "$TEST_DIR/assignments.new"
mv "$TEST_DIR/assignments.new" "$TEST_DIR/assignments"
printf 'yes\n' | bash "$root/infra/setup-notification-permissions.sh" > "$test_dir/output"
: > "$TEST_LOG"
printf 'yes\n' | bash "$root/infra/setup-deployment-permissions.sh" > "$test_dir/output"
grep -q '^role assignment update ' "$TEST_LOG"
jq -e 'any(.[]; .id == "/assignment" and (.condition |
  contains("77777777-2222-3333-4444-555555555555") and contains("66666666-2222-3333-4444-555555555555")))' \
  "$TEST_DIR/assignments" >/dev/null
: > "$TEST_LOG"
printf 'yes\n' | bash "$root/infra/setup-deployment-permissions.sh" > "$test_dir/output"
if grep -q '^role assignment update ' "$TEST_LOG"; then
  echo "An already extended assignment was modified." >&2
  exit 1
fi

# Unrecognised conditions require explicit review and are preserved verbatim.
jq 'map(if .id == "/assignment" then .condition = "((operator-authored) OR (other-grants))" else . end)' \
  "$TEST_DIR/assignments" > "$TEST_DIR/assignments.new"
mv "$TEST_DIR/assignments.new" "$TEST_DIR/assignments"
: > "$TEST_LOG"
printf 'preserve\nyes\n' | bash "$root/infra/setup-deployment-permissions.sh" > "$test_dir/output"
jq -e 'any(.[]; .id == "/assignment" and (.condition |
  startswith("(((operator-authored) OR (other-grants))) OR (") and
  contains("66666666-2222-3333-4444-555555555555")))' "$TEST_DIR/assignments" >/dev/null
grep -q '^role assignment update ' "$TEST_LOG"
: > "$TEST_LOG"
bash "$root/infra/setup-deployment-permissions.sh" </dev/null > "$test_dir/output"
if grep -q '^role assignment update ' "$TEST_LOG"; then
  echo "An explicitly reviewed extension was modified on rerun." >&2
  exit 1
fi

# Never replace a conflicting condition or create a grant after cancellation.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq '. + [{scope:"/subscriptions/subscription-id/resourceGroups/test-rg",roleDefinitionName:"Role Based Access Control Administrator",roleDefinitionId:"/roles/f58310d9-a9f6-439a-9e8d-f62e7b41a168",condition:"different",conditionVersion:"2.0"}]' \
  "$TEST_DIR/assignments" > "$TEST_DIR/assignments.new"
# Set up or clean the isolated resources required by this test scenario.
mv "$TEST_DIR/assignments.new" "$TEST_DIR/assignments"
# Check the expected outcome or safety condition for this regression scenario.
if printf 'yes\n' | bash "$root/infra/setup-deployment-permissions.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected a conflicting RBAC condition to fail." >&2
  # Set up or exercise the behavior covered by this regression test.
  exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -Eq '^role assignment (create|update) ' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Overwrote a conflicting role assignment." >&2
  # Set up or exercise the behavior covered by this regression test.
  exit 1
fi

# Set up or exercise the behavior covered by this regression test.
reset_state
# Check the expected outcome or safety condition for this regression scenario.
if printf 'no\n' | bash "$root/infra/setup-deployment-permissions.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected cancellation." >&2
  # Set up or exercise the behavior covered by this regression test.
  exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^role assignment create ' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Created a role assignment after cancellation." >&2
  # Set up or exercise the behavior covered by this regression test.
  exit 1
fi
# Report the test result or a focused failure reason to the test runner.
echo "Group-scoped deployment permission tests passed."
