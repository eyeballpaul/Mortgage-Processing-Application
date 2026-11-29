#!/usr/bin/env bash
# Set up or exercise the behavior covered by this regression test.
set -euo pipefail
# Confirm legacy cleanup removes only the direct receiver grant and rejects unsafe assignments.

# Configure the test inputs or expected state for the scenario under test.
root="$(cd "$(dirname "$0")/../.." && pwd)"
# Configure the test inputs or expected state for the scenario under test.
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-legacy-role-test.XXXXXXXX")"
# Set up or clean the isolated resources required by this test scenario.
trap 'rm -f -- "$test_dir/az" "$test_dir/roles" "$test_dir/roles.new" "$test_dir/log" "$test_dir/output"; rmdir "$test_dir"' EXIT

# Prepare the fixture or captured output used by the following regression checks.
cat > "$test_dir/az" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$TEST_LOG"
case "$*" in
  "role assignment list "*) cat "$TEST_DIR/roles" ;;
  "role assignment delete --ids "*)
    if [[ "${TEST_FAIL_DELETE:-false}" == true ]]; then exit 1; fi
    jq --arg id "$5" 'map(select(.id != $id))' "$TEST_DIR/roles" > "$TEST_DIR/roles.new"
    mv "$TEST_DIR/roles.new" "$TEST_DIR/roles" ;;
  *) echo "Unexpected az invocation: $*" >&2; exit 1 ;;
esac
MOCK
# Set up or clean the isolated resources required by this test scenario.
chmod +x "$test_dir/az"
# Configure the test inputs or expected state for the scenario under test.
export PATH="$test_dir:$PATH" TEST_LOG="$test_dir/log" TEST_DIR="$test_dir"
# Configure the test inputs or expected state for the scenario under test.
principal=11111111-2222-3333-4444-555555555555
# Configure the test inputs or expected state for the scenario under test.
queue=/subscriptions/sub/resourceGroups/group/providers/Microsoft.ServiceBus/namespaces/bus/queues/submission-notifications
# Configure the test inputs or expected state for the scenario under test.
assignment="$queue/providers/Microsoft.Authorization/roleAssignments/aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
# Configure the test inputs or expected state for the scenario under test.
receiver=/subscriptions/sub/providers/Microsoft.Authorization/roleDefinitions/4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0
# Configure the test inputs or expected state for the scenario under test.
sender=/subscriptions/sub/providers/Microsoft.Authorization/roleDefinitions/69a216fc-b8fb-44d8-bc22-1f3c2cd27a39

# Reset the mock role assignments for an isolated removal scenario.
# Set up or exercise the behavior covered by this regression test.
reset_state() {
  # Set up or exercise the behavior covered by this regression test.
  : > "$TEST_LOG"
  # Verify the resulting state and ensure this regression scenario behaves as expected.
  jq -n --arg id "$assignment" --arg scope "$queue" --arg principal "$principal" --arg receiver "$receiver" --arg sender "$sender" '
    [{id:$id,scope:$scope,principalId:$principal,roleDefinitionId:$receiver},
     {id:($id + "-sender"),scope:$scope,principalId:$principal,roleDefinitionId:$sender}]' > "$TEST_DIR/roles"
}

# Preserve the publisher sender assignment and make repeated cleanup a no-op.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Run the target shell workflow against the isolated test fixtures.
bash "$root/infra/deployment/remove-legacy-receiver.sh" "$principal" "$queue" > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e --arg sender "$sender" 'length == 1 and .[0].roleDefinitionId == $sender' "$TEST_DIR/roles" >/dev/null
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q "^role assignment delete --ids $assignment" "$TEST_LOG"
# Run the target shell workflow against the isolated test fixtures.
bash "$root/infra/deployment/remove-legacy-receiver.sh" "$principal" "$queue" > "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
[[ "$(grep -c '^role assignment delete' "$TEST_LOG")" == 1 ]]

# Inherited access, unexpected IDs, API failures and malformed listings must stop cleanup.
# Set up or exercise the behavior covered by this regression test.
for scenario in inherited wrong-id delete-failure invalid-list; do
  # Set up or exercise the behavior covered by this regression test.
  reset_state
  case "$scenario" in
    # Return the mock response for this test input and keep unexpected calls visible.
    inherited)
      # Verify the test result before proceeding to later scenarios.
      jq '.[0].scope = "/subscriptions/sub"' "$TEST_DIR/roles" > "$TEST_DIR/roles.new";
        # Complete this separate test operation before the next assertion.
        mv "$TEST_DIR/roles.new" "$TEST_DIR/roles" ;;
    # Return the mock response for this test input and keep unexpected calls visible.
    wrong-id)
      # Verify the test result before proceeding to later scenarios.
      jq '.[0].id |= sub("namespaces/bus/"; "namespaces/other/")' "$TEST_DIR/roles" > "$TEST_DIR/roles.new";
        # Complete this separate test operation before the next assertion.
        mv "$TEST_DIR/roles.new" "$TEST_DIR/roles" ;;
    # Return the mock response for this test input and keep unexpected calls visible.
    invalid-list)
      # Report the specific failure or outcome so the test cannot pass silently.
      echo '{}' > "$TEST_DIR/roles" ;;
  esac
  # Check the expected outcome or safety condition for this regression scenario.
  if TEST_FAIL_DELETE=$([[ "$scenario" == delete-failure ]] && echo true || echo false) \
    bash "$root/infra/deployment/remove-legacy-receiver.sh" "$principal" "$queue" > "$test_dir/output" 2>&1; then
    # Report the test result or a focused failure reason to the test runner.
    echo "Expected $scenario to stop role cleanup." >&2;
      # Fail this scenario immediately when its expected safety property is violated.
      exit 1
  fi
  # Check the expected outcome or safety condition for this regression scenario.
  if [[ "$scenario" != delete-failure ]] && grep -q '^role assignment delete' "$TEST_LOG"; then
    # Report the test result or a focused failure reason to the test runner.
    echo "Deleted an assignment despite $scenario." >&2;
      # Fail this scenario immediately when its expected safety property is violated.
      exit 1
  fi
done
# Report the test result or a focused failure reason to the test runner.
echo "Legacy receiver role mock tests passed."
