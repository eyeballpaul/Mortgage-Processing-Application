#!/usr/bin/env bash
# Set up or exercise the behavior covered by this regression test.
set -euo pipefail
# Verify callback add/remove behavior preserves unrelated staff registration settings.
# Set up or exercise the behavior covered by this regression test.
cd "$(dirname "$0")/../.."
# Configure the test inputs or expected state for the scenario under test.
dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-callback-test.XXXXXXXX")"
# Set up or clean the isolated resources required by this test scenario.
trap 'rm -f -- "$dir/az" "$dir/log" "$dir/state" "$dir/output"; rmdir "$dir"' EXIT
# Prepare the fixture or captured output used by the following regression checks.
cat > "$dir/az" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$TEST_LOG"
case "$*" in
  "containerapp show "*)
    if [[ "${TEST_NO_CUSTOM_TLS:-false}" == true ]]; then bindings='[]'
    else bindings='[{"name":"staff.prototype.example","bindingType":"SniEnabled","certificateId":"/certificate"}]'; fi
    jq -cn --argjson bindings "$bindings" '{properties:{configuration:{ingress:{fqdn:"staff.example",customDomains:$bindings}},template:{containers:[{env:[{name:"AzureAd__ClientId",value:"staff-client"}]}]}}}' ;;
  "ad app show "*) cat "$TEST_DIR/state" ;;
  "rest --method patch "*)
    while [[ $# -gt 0 ]]; do
      if [[ "$1" == --body ]]; then body="$2"; break; fi
      shift
    done
    jq -n --argjson body "$body" '{id:"object",web:$body.web}' > "$TEST_DIR/state" ;;
  *) echo "Unexpected command: $*" >&2; exit 1 ;;
esac
MOCK
# Set up or clean the isolated resources required by this test scenario.
chmod +x "$dir/az"
# Configure the test inputs or expected state for the scenario under test.
export PATH="$dir:$PATH" TEST_DIR="$dir" TEST_LOG="$dir/log" AZURE_RESOURCE_GROUP=rg STAFF_CLIENT_ID=staff-client
# The add path is idempotent and preserves the local callback and home page.
# Report the test result or a focused failure reason to the test runner.
echo '{"id":"object","web":{"homePageUrl":"https://existing.example","redirectUris":["https://localhost/signin-oidc"]}}' > "$dir/state"
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Run the target shell workflow against the isolated test fixtures.
bash infra/deployment/sync-staff-callbacks.sh > "$dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '.web.homePageUrl == "https://existing.example" and
  (.web.redirectUris | index("https://localhost/signin-oidc") != null and
    index("https://staff.example/signin-oidc") != null and
    index("https://staff.example/signout-callback-oidc") != null)' "$dir/state" >/dev/null
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q '^rest --method patch ' "$TEST_LOG"

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Run the target shell workflow against the isolated test fixtures.
bash infra/deployment/sync-staff-callbacks.sh > "$dir/output"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^rest --method patch ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "Unchanged callbacks were patched." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi
# The remove path deletes only the two deployed callbacks.
# Configure the test inputs or expected state for the scenario under test.
STAFF_CALLBACK_ACTION=remove bash infra/deployment/sync-staff-callbacks.sh > "$dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '.web.redirectUris == ["https://localhost/signin-oidc"] and .web.homePageUrl == "https://existing.example"' "$dir/state" >/dev/null
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q '^rest --method patch ' "$TEST_LOG"

# Custom-domain callbacks require a secured hostname and preserve local URLs.
if TEST_NO_CUSTOM_TLS=true PROTOTYPE_DNS_ZONE=prototype.example bash infra/deployment/sync-staff-callbacks.sh > "$dir/output" 2>&1; then
  echo "Accepted an unsecured custom staff hostname." >&2; exit 1
fi
PROTOTYPE_DNS_ZONE=prototype.example bash infra/deployment/sync-staff-callbacks.sh > "$dir/output"
jq -e '.web.redirectUris |
  index("https://staff.prototype.example/signin-oidc") != null and
  index("https://staff.prototype.example/signout-callback-oidc") != null' "$dir/state" >/dev/null
PROTOTYPE_DNS_ZONE=prototype.example STAFF_CALLBACK_ACTION=remove bash infra/deployment/sync-staff-callbacks.sh > "$dir/output"
jq -e '.web.redirectUris == ["https://localhost/signin-oidc"]' "$dir/state" >/dev/null
# Report the test result or a focused failure reason to the test runner.
echo "Staff callback synchronization tests passed."
