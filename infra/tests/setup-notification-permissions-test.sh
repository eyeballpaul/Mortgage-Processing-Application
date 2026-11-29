#!/usr/bin/env bash
# Set up or exercise the behavior covered by this regression test.
set -euo pipefail
# Verify notification identities are created only after confirmation and permissions stay constrained.

# Configure the test inputs or expected state for the scenario under test.
root="$(cd "$(dirname "$0")/../.." && pwd)"
# Configure the test inputs or expected state for the scenario under test.
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-permission-test.XXXXXXXX")"
# Set up or clean the isolated resources required by this test scenario.
trap 'rm -f -- "$test_dir/az" "$test_dir/assignment" "$test_dir/identities" "$test_dir/identities.new" "$test_dir/log" "$test_dir/output"; rmdir "$test_dir"' EXIT

# Prepare the fixture or captured output used by the following regression checks.
cat > "$test_dir/az" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$TEST_LOG"
case "$*" in
  "account show --query id --output tsv") echo sub ;;
  "group show --name test-rg --query id --output tsv") echo /subscriptions/sub/resourceGroups/test-rg ;;
  "ad sp show --id github-client --query id --output tsv") echo 11111111-2222-3333-4444-555555555555 ;;
  "role assignment list "*)
    if [[ "${TEST_CHANGED_CONDITION:-false}" == true && "$(grep -c '^role assignment list ' "$TEST_LOG")" -ge 2 ]]; then
      jq -s '.[0].condition = "changed" | .' "$TEST_DIR/assignment"
    else
      jq -s '.' "$TEST_DIR/assignment"
    fi ;;
  "role assignment update --role-assignment "*)
    if [[ "${TEST_FAIL_UPDATE:-false}" == true ]]; then exit 1; fi
    cp "$5" "$TEST_DIR/assignment" ;;
  "identity list "*) cat "$TEST_DIR/identities" ;;
  "identity create "*)
    jq --arg name "$4" '. + [{name:$name}]' "$TEST_DIR/identities" > "$TEST_DIR/identities.new"
    mv "$TEST_DIR/identities.new" "$TEST_DIR/identities" ;;
  "identity show --name mortgage-demo-env-notifications-scaler "*) echo aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee ;;
  "identity show --name mortgage-demo-env-notifications "*) echo 99999999-8888-7777-6666-555555555555 ;;
  "identity show --name mortgage-demo-env-outbox-publisher "*) echo 88888888-7777-6666-5555-444444444444 ;;
  *) echo "Unexpected az invocation: $*" >&2; exit 1 ;;
esac
MOCK
# Set up or clean the isolated resources required by this test scenario.
chmod +x "$test_dir/az"
# Configure the test inputs or expected state for the scenario under test.
export PATH="$test_dir:$PATH" TEST_LOG="$test_dir/log" TEST_DIR="$test_dir" \
  AZURE_RESOURCE_GROUP=test-rg AZURE_CLIENT_ID=github-client

# Restore empty role assignments before each notification permission case.
# Set up or exercise the behavior covered by this regression test.
reset_state() {
  # Set up or exercise the behavior covered by this regression test.
  : > "$TEST_LOG"
  # Report the test result or a focused failure reason to the test runner.
  echo '[]' > "$TEST_DIR/identities"
  # Report the test result or a focused failure reason to the test runner.
  echo '{"id":"/role/one","principalId":"11111111-2222-3333-4444-555555555555","scope":"/subscriptions/sub/resourceGroups/test-rg","roleDefinitionId":"/roles/f58310d9-a9f6-439a-9e8d-f62e7b41a168","condition":"original-condition","conditionVersion":"2.0"}' > "$TEST_DIR/assignment"
}
# Extend the existing conditioned assignment once; rerunning is idempotent.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Prepare the fixture or captured output used by the following regression checks.
printf 'yes\n' | bash "$root/infra/setup-notification-permissions.sh" > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '.condition | startswith("(original-condition) OR (") and
  contains("4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0") and contains("99999999-8888-7777-6666-555555555555") and
  contains("69a216fc-b8fb-44d8-bc22-1f3c2cd27a39") and contains("88888888-7777-6666-5555-444444444444") and
  contains("99999999-8888-7777-6666-555555555555,88888888-7777-6666-5555-444444444444") and
  contains("090c5cfd-751d-490a-894a-3ce6f1109419") and contains("aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee") and
  contains("@Request[Microsoft.Authorization/roleAssignments:PrincipalId]") and
  contains("@Resource[Microsoft.Authorization/roleAssignments:PrincipalId]")' "$TEST_DIR/assignment" >/dev/null
# Check the expected outcome or safety condition for this regression scenario.
[[ "$(grep -c '^identity create' "$TEST_LOG")" == 3 ]]
# Prepare the fixture or captured output used by the following regression checks.
printf 'yes\n' | bash "$root/infra/setup-notification-permissions.sh" > "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
[[ "$(grep -c '^role assignment update' "$TEST_LOG")" == 1 ]]
# Check the expected outcome or safety condition for this regression scenario.
[[ "$(grep -c '^identity create' "$TEST_LOG")" == 3 ]]

# Cancellation and an unconditional administrator role must prevent identity or RBAC changes.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Check the expected outcome or safety condition for this regression scenario.
if printf 'no\n' | bash "$root/infra/setup-notification-permissions.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected cancellation." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -Eq '^identity create|^role assignment update' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Cancellation changed Azure resources." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Surface failed writes and concurrent assignment changes without overwriting them.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq '.condition = null' "$TEST_DIR/assignment" > "$TEST_DIR/identities.new"
# Set up or clean the isolated resources required by this test scenario.
mv "$TEST_DIR/identities.new" "$TEST_DIR/assignment"
# Check the expected outcome or safety condition for this regression scenario.
if printf 'yes\n' | bash "$root/infra/setup-notification-permissions.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "An unconditional administrator role should block setup." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -Eq '^identity create|^role assignment update' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Changed Azure resources despite an unconditional role." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Set up or exercise the behavior covered by this regression test.
reset_state
# Check the expected outcome or safety condition for this regression scenario.
if printf 'yes\n' | TEST_FAIL_UPDATE=true bash "$root/infra/setup-notification-permissions.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected a role update failure." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Set up or exercise the behavior covered by this regression test.
reset_state
# Check the expected outcome or safety condition for this regression scenario.
if printf 'yes\n' | TEST_CHANGED_CONDITION=true bash "$root/infra/setup-notification-permissions.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected a concurrent role change to stop setup." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^role assignment update' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Overwrote a concurrently changed role assignment." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Report the test result or a focused failure reason to the test runner.
echo "Notification permission setup mock tests passed."
