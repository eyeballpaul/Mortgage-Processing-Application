#!/usr/bin/env bash
# Set up or exercise the behavior covered by this regression test.
set -euo pipefail
# Validate private setup-config serialization, secret handling and invalid-input refusal.

# Configure the test inputs or expected state for the scenario under test.
root="$(cd "$(dirname "$0")/../.." && pwd)"
# Configure the test inputs or expected state for the scenario under test.
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-setup-config-test.XXXXXXXX")"
# Set up or clean the isolated resources required by this test scenario.
trap 'rm -f -- "$test_dir/config.json" "$test_dir/output"; rmdir "$test_dir"' EXIT

# Configure the test inputs or expected state for the scenario under test.
config_file="$test_dir/config.json"
# Set up or clean the isolated resources required by this test scenario.
touch "$config_file"
# Configure the test inputs or expected state for the scenario under test.
valid_values=$'11111111-2222-3333-4444-555555555555\n66666666-7777-8888-9999-aaaaaaaaaaaa\nprototype-rg\nuksouth\nregistryname\nsql-server\nstorageaccount\napi-client\nstaff-client\nstaff-secret\naaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\nbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\nowner/repo\n'
# Values arrive through stdin; the resulting configuration must be mode 0600.
# Prepare the fixture or captured output used by the following regression checks.
printf '%s' "$valid_values" | bash "$root/infra/deployment/write-setup-config.sh" "$config_file" > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '
  .subscriptionId == "11111111-2222-3333-4444-555555555555" and
  .tenantId == "66666666-7777-8888-9999-aaaaaaaaaaaa" and
  .resourceGroup == "prototype-rg" and
  .staffClientSecret == "staff-secret" and
  .productsApiKey == "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" and
  .eligibilityApiKey == "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" and
  .githubRepository == "owner/repo" and
  .confirmed == true and .configureGitHub == true
' "$config_file" >/dev/null
# Check the expected outcome or safety condition for this regression scenario.
[[ "$(python3 -c 'import os, sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$config_file")" == 0o600 ]]
# Check the expected outcome or safety condition for this regression scenario.
[[ ! -s "$test_dir/output" ]]

# Malformed subscription identifiers must not overwrite the valid setup file.
# Check the expected outcome or safety condition for this regression scenario.
if printf '%s' "${valid_values/11111111-2222-3333-4444-555555555555/not-a-subscription}" |
  # Run the target shell workflow against the isolated test fixtures.
  bash "$root/infra/deployment/write-setup-config.sh" "$config_file" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected invalid subscription input to be rejected." >&2
  # Set up or exercise the behavior covered by this regression test.
  exit 1
fi

# Report the test result or a focused failure reason to the test runner.
echo "Private setup config tests passed."
