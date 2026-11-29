#!/usr/bin/env bash
# Set up or exercise the behavior covered by this regression test.
set -euo pipefail
# Verify foundation stack ownership, no-op detection and migration-marker safety.
# Set up or exercise the behavior covered by this regression test.
cd "$(dirname "$0")/../.."
# Configure the test inputs or expected state for the scenario under test.
dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-foundation-test.XXXXXXXX")"
# Set up or clean the isolated resources required by this test scenario.
trap 'rm -f -- "$dir/az" "$dir/log" "$dir/output" "$dir/template.json" "$dir/parameters.json" "$dir/canonical.json" "$dir/migrated-sha"; rmdir "$dir"' EXIT

# Prepare the fixture or captured output used by the following regression checks.
cat > "$dir/az" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$TEST_LOG"
case "$*" in
  "account show "*) echo sub ;;
  "group show "*) echo /subscriptions/sub/resourceGroups/rg ;;
  "stack group list "*) echo "${TEST_STACKS:-[]}" ;;
  "stack group show "*)
    if [[ -n "${STACK_MIGRATED_SHA:-}" && -f "$TEST_DIR/migrated-sha" ]]; then
      jq --arg sha "$STACK_MIGRATED_SHA" '.tags["pd-migrated-sha"] = $sha' <<< "$TEST_STACK"
    else
      echo "$TEST_STACK"
    fi
    ;;
  "stack group create "*)
    if [[ -n "${STACK_MIGRATED_SHA:-}" ]]; then
      printf '%s' "$STACK_MIGRATED_SHA" > "$TEST_DIR/migrated-sha"
    fi
    ;;
  "bicep build "*) cat "$TEST_DIR/template.json" ;;
  *) echo "Unexpected Azure command: $*" >&2; exit 1 ;;
esac
MOCK
# Set up or clean the isolated resources required by this test scenario.
chmod +x "$dir/az"
# Configure the test inputs or expected state for the scenario under test.
export PATH="$dir:$PATH" TEST_DIR="$dir" TEST_LOG="$dir/log"
# Configure the test inputs or expected state for the scenario under test.
export AZURE_SUBSCRIPTION_ID=sub AZURE_RESOURCE_GROUP=rg STACK_PARAMETERS="$dir/parameters.json"
# Prepare the fixture or captured output used by the following regression checks.
cat > "$dir/template.json" <<'JSON'
{"resources":[{"type":"Microsoft.Network/virtualNetworks","name":"demo"}]}
JSON
# Prepare the fixture or captured output used by the following regression checks.
cat > "$dir/parameters.json" <<'JSON'
{"parameters":{"createSqlServer":{"value":false},"deployAlerts":{"value":true}}}
JSON
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -cS '.parameters' "$STACK_PARAMETERS" > "$dir/canonical.json"
# Configure the test inputs or expected state for the scenario under test.
fingerprint="$(cat "$dir/template.json" "$dir/canonical.json" | openssl dgst -sha256 | awk '{print $NF}')"
# Configure the test inputs or expected state for the scenario under test.
group=/subscriptions/sub/resourceGroups/rg
# Build the mock stack object used to test ownership and fingerprint handling.
# Set up or exercise the behavior covered by this regression test.
stack_json() {
  # Verify the resulting state and ensure this regression scenario behaves as expected.
  jq -cn --arg group "$group" --arg resource "$1" --arg fingerprint "$2" \
    '{id:($group + "/providers/Microsoft.Resources/deploymentStacks/pd-foundation"),
      tags:{"pd-owner":"mortgage-prototype","pd-target":"foundation","pd-template-sha":$fingerprint},
      resources:[{status:"managed",id:$resource}]}'
}
# Configure the test inputs or expected state for the scenario under test.
export TEST_STACK
# Configure the test inputs or expected state for the scenario under test.
TEST_STACK="$(stack_json "$group/providers/Microsoft.Network/virtualNetworks/demo" "$fingerprint")"

# Require explicit authorization to initialize stack ownership over existing resources.
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if bash infra/deployment/foundation-stack.sh > "$dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "An uninitialized foundation was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^stack group create ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "An unplanned foundation was created." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Stable inputs are a no-op; an approved migration fingerprint is stored on the stack.
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
ALLOW_CREATE=true bash infra/deployment/foundation-stack.sh > "$dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q '^stack group create .*--action-on-unmanage deleteResources' "$TEST_LOG"

# Reject unrelated resources, out-of-scope IDs and malformed migration markers.
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
TEST_STACKS='[{"name":"pd-foundation"}]' bash infra/deployment/foundation-stack.sh > "$dir/output"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^stack group create ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "An unchanged foundation was reapplied." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
TEST_STACKS='[{"name":"pd-foundation"}]' STACK_MIGRATED_SHA="$fingerprint" \
  bash infra/deployment/foundation-stack.sh > "$dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q "^stack group create .*pd-migrated-sha=$fingerprint" "$TEST_LOG"

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
TEST_STACKS='[{"name":"pd-foundation"}]' STACK_MIGRATED_SHA="$fingerprint" \
  bash infra/deployment/foundation-stack.sh > "$dir/output"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^stack group create ' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "An unchanged migration marker reapplied the foundation." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
TEST_STACKS='[{"name":"pd-foundation"}]' \
  TEST_STACK="$(stack_json "$group/providers/Microsoft.Network/virtualNetworks/demo" "different")" \
  bash infra/deployment/foundation-stack.sh > "$dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q '^stack group create .*--action-on-unmanage deleteResources' "$TEST_LOG"

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_STACKS='[{"name":"pd-foundation"}]' \
  TEST_STACK="$(stack_json "$group/providers/Microsoft.App/containerApps/other" "$fingerprint")" \
  bash infra/deployment/foundation-stack.sh > "$dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A foundation stack owning an app was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^stack group create ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "An unsafe foundation was applied." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_STACKS='[{"name":"pd-foundation"}]' \
  TEST_STACK="$(stack_json "/subscriptions/other/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/demo" "$fingerprint")" \
  bash infra/deployment/foundation-stack.sh > "$dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "An out-of-scope resource was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^stack group create ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "An out-of-scope stack was applied." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_STACKS='[{"name":"pd-foundation"}]' STACK_MIGRATED_SHA=invalid \
  bash infra/deployment/foundation-stack.sh > "$dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "An invalid migration marker was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^stack group create ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "An invalid migration marker was applied." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# A valid marker must not overwrite a foundation changed after bootstrap.
: > "$TEST_LOG"
if TEST_STACKS='[{"name":"pd-foundation"}]' STACK_MIGRATED_SHA="$fingerprint" \
  TEST_STACK="$(stack_json "$group/providers/Microsoft.Network/virtualNetworks/demo" "different")" \
  bash infra/deployment/foundation-stack.sh > "$dir/output" 2>&1; then
  # Report the safety failure.
  echo "A changed deployed foundation accepted a stale migration marker." >&2
  # Fail without allowing an infrastructure deployment.
  exit 1
fi
# Confirm the stale marker did not trigger a stack update.
if grep -q '^stack group create ' "$TEST_LOG"; then
  # Report the unexpected deployment.
  echo "A stale migration marker reapplied the foundation." >&2
  # Fail the regression scenario.
  exit 1
fi

# A valid but mismatched input fingerprint must also be rejected.
: > "$TEST_LOG"
if TEST_STACKS='[{"name":"pd-foundation"}]' \
  STACK_MIGRATED_SHA=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb \
  bash infra/deployment/foundation-stack.sh > "$dir/output" 2>&1; then
  # Report an incorrect input fingerprint.
  echo "A different migration fingerprint was accepted." >&2
  # Fail this regression scenario.
  exit 1
fi
# Confirm no update occurred for the mismatched inputs.
if grep -q '^stack group create ' "$TEST_LOG"; then
  # Report the unexpected deployment.
  echo "A mismatched migration fingerprint reapplied the foundation." >&2
  # Fail this regression scenario.
  exit 1
fi

# The shared foundation template must never take ownership of application workloads.
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq '.resources += [{"type":"Microsoft.App/containerApps","name":"unexpected"}]' "$dir/template.json" > "$dir/output"
# Set up or clean the isolated resources required by this test scenario.
mv "$dir/output" "$dir/template.json"
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_STACKS='[{"name":"pd-foundation"}]' bash infra/deployment/foundation-stack.sh > "$dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "An application in the foundation template was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^stack group create ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "An unsafe template was applied." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi
# Report the test result or a focused failure reason to the test runner.
echo "Foundation stack tests passed."
