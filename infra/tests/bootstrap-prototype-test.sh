#!/usr/bin/env bash
# Set up or exercise the behavior covered by this regression test.
set -euo pipefail
# Exercise fresh-setup preflight refusal and failure reporting using mocked CLIs.

# Configure the test inputs or expected state for the scenario under test.
root="$(cd "$(dirname "$0")/../.." && pwd)"
# Configure the test inputs or expected state for the scenario under test.
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-bootstrap-test.XXXXXXXX")"
# Set up or clean the isolated resources required by this test scenario.
trap 'rm -f -- "$test_dir/az" "$test_dir/gh" "$test_dir/uuidgen" "$test_dir/log" "$test_dir/output"; rmdir "$test_dir"' EXIT

# Prepare the fixture or captured output used by the following regression checks.
cat > "$test_dir/az" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$TEST_LOG"
case "$*" in
  "account show --output none") exit 0 ;;
  "account show --query id --output tsv") echo subscription-id ;;
  "account show --query tenantId --output tsv") echo tenant-id ;;
  "ad signed-in-user show --query userPrincipalName --output tsv") echo admin@example.test ;;
  "group exists --name prototype-rg --output tsv") echo false ;;
  "ad user show --id staff@example.test --query id --output tsv") echo 11111111-2222-3333-4444-555555555555 ;;
  "ad app list --filter displayName eq "*)
    if [[ "${TEST_FAIL_GROUP_CREATE:-false}" == true ]]; then
      echo '[]'
    else
      echo '[{"displayName":"Mortgage API"}]'
    fi ;;
  "group create --name prototype-rg --location uksouth --output none")
    if [[ "${TEST_FAIL_GROUP_CREATE:-false}" == true ]]; then exit 1; fi ;;
  *) echo "Unexpected az invocation: $*" >&2; exit 1 ;;
esac
MOCK
# Prepare the fixture or captured output used by the following regression checks.
cat > "$test_dir/gh" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$TEST_LOG"
case "$*" in
  "auth status --hostname github.com") exit 0 ;;
  "repo view owner/repo --json nameWithOwner --jq .nameWithOwner") echo owner/repo ;;
  "api repos/owner/repo --jq "*) echo '{"owner":"owner","owner_id":123,"name":"repo","id":456}' ;;
  *) echo "Unexpected gh invocation: $*" >&2; exit 1 ;;
esac
MOCK
# Prepare the fixture or captured output used by the following regression checks.
cat > "$test_dir/uuidgen" <<'MOCK'
#!/usr/bin/env bash
echo 11111111-2222-3333-4444-555555555555
MOCK
# Set up or clean the isolated resources required by this test scenario.
chmod +x "$test_dir/az" "$test_dir/gh" "$test_dir/uuidgen"
# Configure the test inputs or expected state for the scenario under test.
export PATH="$test_dir:$PATH" TEST_LOG="$test_dir/log"

# Existing app registrations are not adopted and must stop before any Azure mutation.
# Configure the test inputs or expected state for the scenario under test.
inputs=$'owner/repo\nstaff@example.test\nprototype-rg\n'
# Check the expected outcome or safety condition for this regression scenario.
if printf '%s' "$inputs" | bash "$root/infra/bootstrap-prototype.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected existing app registration to stop fresh bootstrap." >&2
  # Set up or exercise the behavior covered by this regression test.
  exit 1
fi
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q "will not adopt or overwrite it" "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
if grep -Eq '^group create|^ad app create|^ad sp create' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Fresh bootstrap changed Azure before refusing the existing app." >&2
  # Set up or exercise the behavior covered by this regression test.
  exit 1
fi

# If group creation fails after confirmation, the phase-specific recovery warning is shown.
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
inputs=$'owner/repo\nstaff@example.test\nprototype-rg\n\n\n\n\nyes\n'
# Check the expected outcome or safety condition for this regression scenario.
if printf '%s' "$inputs" | TEST_FAIL_GROUP_CREATE=true \
  bash "$root/infra/bootstrap-prototype.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected the mocked resource-group creation to fail." >&2
  # Set up or exercise the behavior covered by this regression test.
  exit 1
fi
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q "Bootstrap stopped while creating the resource group and Entra applications" "$test_dir/output"
# Report the test result or a focused failure reason to the test runner.
echo "Fresh bootstrap preflight tests passed."
