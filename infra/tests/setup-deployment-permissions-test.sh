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
  "identity show --name mortgage-demo-env-pull --resource-group test-rg --query principalId --output tsv") echo 22222222-2222-3333-4444-555555555555 ;;
  "identity show --name mortgage-demo-env-mortgages --resource-group test-rg --query principalId --output tsv") echo 33333333-2222-3333-4444-555555555555 ;;
  "identity show --name mortgage-demo-env-customer-sessions --resource-group test-rg --query principalId --output tsv") echo 44444444-2222-3333-4444-555555555555 ;;
  "identity show --name mortgage-demo-env-staff --resource-group test-rg --query principalId --output tsv") echo 55555555-2222-3333-4444-555555555555 ;;
  "role definition list --name "*" --output json")
    role="${5}"
    case "$role" in
      "AcrPush") id=aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa ;;
      "AcrPull") id=bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb ;;
      "Storage Blob Data Contributor") id=cccccccc-cccc-cccc-cccc-cccccccccccc ;;
      "Azure Service Bus Data Sender") id=dddddddd-dddd-dddd-dddd-dddddddddddd ;;
      "Azure Service Bus Data Receiver") id=eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee ;;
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
      '. + [{scope:$scope,roleDefinitionName:"Role Based Access Control Administrator",roleDefinitionId:("/roles/" + $role),condition:$condition,conditionVersion:"2.0"}]' \
      "$TEST_DIR/assignments" > "$TEST_DIR/assignments.new"
    mv "$TEST_DIR/assignments.new" "$TEST_DIR/assignments" ;;
  *) echo "Unexpected az invocation: $*" >&2; exit 1 ;;
esac
MOCK
# Set up or clean the isolated resources required by this test scenario.
chmod +x "$test_dir/az"
# Configure the test inputs or expected state for the scenario under test.
export PATH="$test_dir:$PATH" TEST_LOG="$test_dir/log" TEST_DIR="$test_dir" \
  AZURE_RESOURCE_GROUP=test-rg AZURE_CLIENT_ID=github-client

# Restore empty role assignments before each permission-management case.
# Set up or exercise the behavior covered by this regression test.
reset_state() {
  # Set up or exercise the behavior covered by this regression test.
  : > "$TEST_LOG"
  # Prepare the fixture or captured output used by the following regression checks.
  cat > "$TEST_DIR/assignments" <<'JSON'
[{"scope":"/subscriptions/subscription-id/resourceGroups/test-rg","roleDefinitionName":"Contributor","roleDefinitionId":"/roles/contributor","condition":null}]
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
    contains("eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee") and
    contains("11111111-2222-3333-4444-555555555555") and
    contains("55555555-2222-3333-4444-555555555555") and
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
if grep -q '^role assignment create ' "$TEST_LOG"; then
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
