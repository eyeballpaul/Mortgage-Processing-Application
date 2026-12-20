#!/usr/bin/env bash
# Set up or exercise the behavior covered by this regression test.
set -euo pipefail
# Mock Azure to verify stack ownership, change detection and safe app lifecycle rules.
# Set up or exercise the behavior covered by this regression test.
cd "$(dirname "$0")/../.."
# Configure the test inputs or expected state for the scenario under test.
dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-stack-test.XXXXXXXX")"
# Set up or clean the isolated resources required by this test scenario.
trap 'rm -f -- "$dir/az" "$dir/log" "$dir/output" "$dir/template.json" "$dir/parameters.json" "$dir/config.json" "$dir/updated-stack"; rmdir "$dir"' EXIT

# Prepare the fixture or captured output used by the following regression checks.
cat > "$dir/az" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$TEST_LOG"
case "$*" in
  "account show "*) echo sub ;;
  "group show "*) echo /subscriptions/sub/resourceGroups/rg ;;
  "acr show "*) echo test.azurecr.io ;;
  "containerapp list "*) if [[ -n "${TEST_APPS:-}" ]]; then echo "$TEST_APPS"; else echo '[{"name":"ca-pd-mortgage-eligibility-api"}]'; fi ;;
  "containerapp job list "*) echo "${TEST_JOBS:-[]}" ;;
  "containerapp job show "*)
    jq -n --arg id "/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/jobs/job-pd-mortgage-outbox-recovery" \
      --arg image "${TEST_RECOVERY_IMAGE:-test.azurecr.io/outbox-publisher:latest}" \
      '{id:$id,tags:{application:"pd-mortgages-demo",managedBy:"bicep"},properties:{template:{containers:[{image:$image}]}}}' ;;
  "containerapp show "*)
    name="$6"
    case "$name" in ca-pd-mortgage-outbox-publisher) image=outbox-publisher ;; ca-pd-mortgage-staff-web) image=mortgages-staff-web ;; *) image=eligibility-api ;; esac
    jq -n --arg id "/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/containerApps/$name" \
      --arg image "test.azurecr.io/$image:latest" --argjson domains "${TEST_DOMAINS:-[]}" \
      '{id:$id,tags:{application:"pd-mortgages-demo",managedBy:"bicep"},properties:{configuration:{ingress:{customDomains:$domains}},template:{containers:[{image:$image}]}}}' ;;
  "stack group list "*) echo "${TEST_STACKS:-[]}" ;;
  "stack group show "*)
    if [[ -f "$TEST_DIR/updated-stack" ]]; then cat "$TEST_DIR/updated-stack"; else echo "$TEST_STACK"; fi ;;
  "stack group create "*)
    if [[ "$*" == *"pd-app-outbox-publisher"* ]]; then
      jq --arg resource "/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/containerApps/ca-pd-mortgage-outbox-publisher" \
        --arg recovery "/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/jobs/job-pd-mortgage-outbox-recovery" \
        '.resources = [{status:"managed",id:$resource},{status:"managed",id:$recovery}]' <<< "$TEST_STACK" > "$TEST_DIR/updated-stack"
    fi ;;
  "stack group delete "*) : ;;
  "bicep build "*) cat "$TEST_DIR/template.json" ;;
  *) echo "Unexpected Azure command: $*" >&2; exit 1 ;;
esac
MOCK
# Set up or clean the isolated resources required by this test scenario.
chmod +x "$dir/az"
# Configure the test inputs or expected state for the scenario under test.
export PATH="$dir:$PATH" TEST_DIR="$dir" TEST_LOG="$dir/log"
# Configure the test inputs or expected state for the scenario under test.
export AZURE_SUBSCRIPTION_ID=sub AZURE_RESOURCE_GROUP=rg AZURE_CONTAINER_REGISTRY=test
# Configure the test inputs or expected state for the scenario under test.
export STACK_SERVICE=eligibility-api STACK_IMAGE=test.azurecr.io/eligibility-api:latest
# Configure the test inputs or expected state for the scenario under test.
export STACK_PARAMETERS="$dir/parameters.json"
# Prepare the fixture or captured output used by the following regression checks.
cat > "$dir/template.json" <<'JSON'
{"resources":[{"type":"Microsoft.App/containerApps","name":"[parameters('name')]"}]}
JSON
# Prepare the fixture or captured output used by the following regression checks.
cat > "$dir/parameters.json" <<'JSON'
{"parameters":{"name":{"value":"ca-pd-mortgage-eligibility-api"},"environmentId":{"value":"/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/managedEnvironments/cae-pd-mortgage-prototype"},"imageRef":{"value":"test.azurecr.io/eligibility-api:latest"},"tags":{"value":{"application":"pd-mortgages-demo","managedBy":"bicep"}}}}
JSON
# Configure the test inputs or expected state for the scenario under test.
group=/subscriptions/sub/resourceGroups/rg
# Configure the test inputs or expected state for the scenario under test.
resource="$group/providers/Microsoft.App/containerApps/ca-pd-mortgage-eligibility-api"
# Create a mock deployment-stack response with the requested owner and resource.
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -cS '.parameters | to_entries | map(select(.key != "imageRef" and .key != "tags")) | from_entries' \
  "$STACK_PARAMETERS" > "$dir/config.json"
# Configure the test inputs or expected state for the scenario under test.
fingerprint="$(cat "$dir/template.json" "$dir/config.json" | openssl dgst -sha256 | awk '{print $NF}')"
# Set up or exercise the behavior covered by this regression test.
stack_json() {
  # Verify the resulting state and ensure this regression scenario behaves as expected.
  jq -cn --arg group "$group" --arg target "$1" --arg resource "$2" --arg fingerprint "$3" \
    '{id:($group + "/providers/Microsoft.Resources/deploymentStacks/pd-app-" + $target),
      tags:{"pd-owner":"mortgage-prototype","pd-target":$target,"pd-template-sha":$fingerprint},
      resources:[{status:"managed",id:$resource}]}'
}
# Configure the test inputs or expected state for the scenario under test.
export TEST_STACK
# Configure the test inputs or expected state for the scenario under test.
TEST_STACK="$(stack_json eligibility-api "$resource" "$fingerprint")"

# New stack adoption must be explicitly authorized; a normal apply is read-only on refusal.
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if STACK_ACTION=apply bash infra/deployment/app-stack.sh > "$dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Unplanned stack adoption was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^stack group create ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "An unplanned stack was created." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# An authorized first apply creates the stack, while an unchanged fingerprint is a no-op.
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
ALLOW_CREATE=true STACK_ACTION=apply bash infra/deployment/app-stack.sh > "$dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q '^stack group create ' "$TEST_LOG"

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
TEST_STACKS='[{"name":"pd-app-eligibility-api"}]' STACK_ACTION=apply \
  bash infra/deployment/app-stack.sh > "$dir/output"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^stack group create ' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "An unchanged stack was reapplied." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Changing only deployment mode must update the stack, including when reverting.
for modes in 'cold warm' 'warm cold'; do
  read -r previous next <<< "$modes"
  jq --arg mode "$previous" '.parameters.deploymentMode.value = $mode' "$STACK_PARAMETERS" > "$dir/output"
  mv "$dir/output" "$STACK_PARAMETERS"
  jq -cS '.parameters | to_entries | map(select(.key != "imageRef" and .key != "tags")) | from_entries' \
    "$STACK_PARAMETERS" > "$dir/config.json"
  mode_fingerprint="$(cat "$dir/template.json" "$dir/config.json" | openssl dgst -sha256 | awk '{print $NF}')"
  jq --arg mode "$next" '.parameters.deploymentMode.value = $mode' "$STACK_PARAMETERS" > "$dir/output"
  mv "$dir/output" "$STACK_PARAMETERS"
  : > "$TEST_LOG"
  TEST_STACKS='[{"name":"pd-app-eligibility-api"}]' \
    TEST_STACK="$(stack_json eligibility-api "$resource" "$mode_fingerprint")" \
    STACK_ACTION=apply bash infra/deployment/app-stack.sh > "$dir/output"
  grep -q '^stack group create ' "$TEST_LOG"
done
jq 'del(.parameters.deploymentMode)' "$STACK_PARAMETERS" > "$dir/output"
mv "$dir/output" "$STACK_PARAMETERS"

# A missing resource must be recreated even if its existing stack fingerprint matches.
: > "$TEST_LOG"
TEST_STACKS='[{"name":"pd-app-eligibility-api"}]' TEST_APPS='[]' \
  STACK_ACTION=apply ALLOW_CREATE=true bash infra/deployment/app-stack.sh > "$dir/output"
grep -q '^stack group create ' "$TEST_LOG"

# The same recovery applies to a missing bootstrap job with an existing stack.
cat > "$dir/template.json" <<'JSON'
{"resources":[{"type":"Microsoft.App/jobs","name":"job-pd-mortgage-db-bootstrap"}]}
JSON
cat > "$dir/parameters.json" <<'JSON'
{"parameters":{"environmentName":{"value":"cae-pd-mortgage-prototype"},"environmentId":{"value":"/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/managedEnvironments/cae-pd-mortgage-prototype"},"imageRef":{"value":"test.azurecr.io/database-bootstrap:latest"},"tags":{"value":{"application":"pd-mortgages-demo","managedBy":"bicep"}}}}
JSON
jq -cS '.parameters | to_entries | map(select(.key != "imageRef" and .key != "tags")) | from_entries' \
  "$STACK_PARAMETERS" > "$dir/config.json"
job_fingerprint="$(cat "$dir/template.json" "$dir/config.json" | openssl dgst -sha256 | awk '{print $NF}')"
: > "$TEST_LOG"
TEST_STACKS='[{"name":"pd-app-database-bootstrap"}]' \
  TEST_STACK="$(stack_json database-bootstrap "$group/providers/Microsoft.App/jobs/job-pd-mortgage-db-bootstrap" "$job_fingerprint")" \
  STACK_SERVICE=database-bootstrap STACK_IMAGE=test.azurecr.io/database-bootstrap:latest \
  STACK_ACTION=apply ALLOW_CREATE=true bash infra/deployment/app-stack.sh > "$dir/output"
grep -q '^stack group create ' "$TEST_LOG"

# Restore the application fixture for the remaining safety checks.
cat > "$dir/template.json" <<'JSON'
{"resources":[{"type":"Microsoft.App/containerApps","name":"[parameters('name')]"}]}
JSON
cat > "$dir/parameters.json" <<'JSON'
{"parameters":{"name":{"value":"ca-pd-mortgage-eligibility-api"},"environmentId":{"value":"/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/managedEnvironments/cae-pd-mortgage-prototype"},"imageRef":{"value":"test.azurecr.io/eligibility-api:latest"},"tags":{"value":{"application":"pd-mortgages-demo","managedBy":"bicep"}}}}
JSON
jq -cS '.parameters | to_entries | map(select(.key != "imageRef" and .key != "tags")) | from_entries' \
  "$STACK_PARAMETERS" > "$dir/config.json"

# Secret fingerprints require the stable key, detect rotation, and never expose secret material.
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq '.parameters = {"secret":{"type":"secureString"}}' "$dir/template.json" > "$dir/output"
# Set up or clean the isolated resources required by this test scenario.
mv "$dir/output" "$dir/template.json"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq '.parameters.secret = {"value":"first-secret"}' "$dir/parameters.json" > "$dir/output"
# Set up or clean the isolated resources required by this test scenario.
mv "$dir/output" "$dir/parameters.json"
# Configure the test inputs or expected state for the scenario under test.
export DEPLOYMENT_FINGERPRINT_KEY=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
# Configure the test inputs or expected state for the scenario under test.
secret_fingerprint="$(ruby -ropenssl -rjson -e 'print OpenSSL::HMAC.hexdigest("SHA256", [ENV.fetch("DEPLOYMENT_FINGERPRINT_KEY")].pack("H*"), JSON.generate([["secret", "first-secret"]]))')"
# Configure the test inputs or expected state for the scenario under test.
secure_fingerprint="$({ cat "$dir/template.json" "$dir/config.json"; printf '%s' "$secret_fingerprint"; } | openssl dgst -sha256 | awk '{print $NF}')"
# Refuse a stack that manages any resource other than the expected application.
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if DEPLOYMENT_FINGERPRINT_KEY='' TEST_STACKS='[{"name":"pd-app-eligibility-api"}]' \
  STACK_ACTION=apply bash infra/deployment/app-stack.sh > "$dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Missing secret fingerprint key was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^stack group create ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "Stack changed without a fingerprint key." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi
# Missing resources and conditional templates must not be silently adopted or deployed.
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
TEST_STACKS='[{"name":"pd-app-eligibility-api"}]' \
  TEST_STACK="$(stack_json eligibility-api "$resource" "$secure_fingerprint")" \
  STACK_ACTION=apply bash infra/deployment/app-stack.sh > "$dir/output"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^stack group create ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "An unchanged secret caused an update." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq '.parameters.secret.value = "rotated-secret"' "$dir/parameters.json" > "$dir/output"
# Set up or clean the isolated resources required by this test scenario.
mv "$dir/output" "$dir/parameters.json"
# Declared applications cannot be deleted through the retired-service path.
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
TEST_STACKS='[{"name":"pd-app-eligibility-api"}]' \
  TEST_STACK="$(stack_json eligibility-api "$resource" "$secure_fingerprint")" \
  STACK_ACTION=apply bash infra/deployment/app-stack.sh > "$dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q '^stack group create ' "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q 'first-secret\|rotated-secret\|0123456789abcdef0123456789abcdef' "$TEST_LOG" "$dir/output"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Secret material appeared in output." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq 'del(.parameters)' "$dir/template.json" > "$dir/output"
# Set up or clean the isolated resources required by this test scenario.
mv "$dir/output" "$dir/template.json"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq 'del(.parameters.secret)' "$dir/parameters.json" > "$dir/output"
# Set up or clean the isolated resources required by this test scenario.
mv "$dir/output" "$dir/parameters.json"

# The publisher stack may add the recovery job alongside the existing publisher app.
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_STACKS='[{"name":"pd-app-eligibility-api"}]' \
  TEST_STACK="$(stack_json eligibility-api "$group/providers/Microsoft.App/containerApps/unrelated" "$fingerprint")" \
  STACK_ACTION=apply bash infra/deployment/app-stack.sh > "$dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A stack managing an unrelated app was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^stack group create \|^stack group delete ' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "An unverified stack was changed." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# A removed service can be deleted only when its stack still owns the expected app.
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_STACKS='[{"name":"pd-app-eligibility-api"}]' TEST_APPS='[]' STACK_ACTION=apply \
  bash infra/deployment/app-stack.sh > "$dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "An absent app was created without authorization." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^stack group create ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "An unplanned app was created." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Verify the resulting state and ensure this regression scenario behaves as expected.
jq '.resources[0].condition = false' "$dir/template.json" > "$dir/output"
# Set up or clean the isolated resources required by this test scenario.
mv "$dir/output" "$dir/template.json"
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_STACKS='[{"name":"pd-app-eligibility-api"}]' STACK_ACTION=apply \
  bash infra/deployment/app-stack.sh > "$dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A conditional application declaration was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^stack group create ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "An unsafe template was applied." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_STACKS='[{"name":"pd-app-eligibility-api"}]' STACK_ACTION=delete \
  bash infra/deployment/app-stack.sh > "$dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A declared application was deleted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^stack group delete ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "A declared stack was deleted." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Prepare the fixture or captured output used by the following regression checks.
cat > "$dir/template.json" <<'JSON'
{"resources":[{"type":"Microsoft.App/containerApps","name":"ca-pd-mortgage-outbox-publisher"},{"type":"Microsoft.App/jobs","name":"job-pd-mortgage-outbox-recovery"}]}
JSON
# Prepare the fixture or captured output used by the following regression checks.
cat > "$dir/parameters.json" <<'JSON'
{"parameters":{"environmentId":{"value":"/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/managedEnvironments/cae-pd-mortgage-prototype"},"imageRef":{"value":"test.azurecr.io/outbox-publisher:latest"},"appTags":{"value":{"application":"pd-mortgages-demo","managedBy":"bicep"}}}}
JSON
# Configure the test inputs or expected state for the scenario under test.
TEST_APPS='[{"name":"ca-pd-mortgage-outbox-publisher"}]' \
  TEST_STACKS='[{"name":"pd-app-outbox-publisher"}]' \
  TEST_STACK="$(stack_json outbox-publisher "$group/providers/Microsoft.App/containerApps/ca-pd-mortgage-outbox-publisher" "$fingerprint")" \
  STACK_SERVICE=outbox-publisher STACK_IMAGE=test.azurecr.io/outbox-publisher:latest \
  STACK_PARAMETERS="$dir/parameters.json" STACK_ACTION=apply ALLOW_CREATE=true \
  bash infra/deployment/app-stack.sh > "$dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q '^stack group create ' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q -- '--action-on-unmanage deleteResources' "$TEST_LOG"
# Set up or clean the isolated resources required by this test scenario.
rm -f -- "$dir/updated-stack"

publisher_resource="$group/providers/Microsoft.App/containerApps/ca-pd-mortgage-outbox-publisher"
recovery_resource="$group/providers/Microsoft.App/jobs/job-pd-mortgage-outbox-recovery"
publisher_stack="$(stack_json outbox-publisher "$publisher_resource" "$fingerprint" |
  jq -c --arg recovery "$recovery_resource" '.resources += [{status:"managed",id:$recovery}]')"
TEST_STACKS='[{"name":"pd-app-outbox-publisher"}]' TEST_STACK="$publisher_stack" \
  STACK_SERVICE=outbox-publisher STACK_ACTION=check bash infra/deployment/app-stack.sh > "$dir/output"

: > "$TEST_LOG"
foreign_stack="$(jq -c '.resources[1].id += "-foreign"' <<< "$publisher_stack")"
if TEST_STACKS='[{"name":"pd-app-outbox-publisher"}]' TEST_STACK="$foreign_stack" \
  STACK_SERVICE=outbox-publisher STACK_ACTION=check bash infra/deployment/app-stack.sh > "$dir/output" 2>&1; then
  echo "An unrelated recovery resource was accepted." >&2
  exit 1
fi

: > "$TEST_LOG"
if TEST_APPS='[{"name":"ca-pd-mortgage-outbox-publisher"}]' \
  TEST_JOBS='[{"name":"job-pd-mortgage-outbox-recovery"}]' TEST_RECOVERY_IMAGE=test.azurecr.io/foreign:latest \
  TEST_STACKS='[{"name":"pd-app-outbox-publisher"}]' TEST_STACK="$publisher_stack" \
  STACK_SERVICE=outbox-publisher STACK_IMAGE=test.azurecr.io/outbox-publisher:latest \
  STACK_PARAMETERS="$dir/parameters.json" STACK_ACTION=apply bash infra/deployment/app-stack.sh > "$dir/output" 2>&1; then
  echo "A recovery job with an unexpected image was accepted." >&2
  exit 1
fi
if grep -q '^stack group create ' "$TEST_LOG"; then
  echo "A stack was changed after recovery job validation failed." >&2
  exit 1
fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
TEST_STACKS='[{"name":"pd-app-retired-app"}]' \
  TEST_STACK="$(stack_json retired-app "$group/providers/Microsoft.App/containerApps/retired-app" "$fingerprint")" \
  STACK_SERVICE=retired-app STACK_ACTION=delete bash infra/deployment/app-stack.sh > "$dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q '^stack group delete .*--action-on-unmanage deleteResources' "$TEST_LOG"

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_STACKS='[{"name":"pd-app-retired-app"}]' \
  TEST_STACK="$(stack_json retired-app "$group/providers/Microsoft.Sql/servers/unrelated" "$fingerprint")" \
  STACK_SERVICE=retired-app STACK_ACTION=delete bash infra/deployment/app-stack.sh > "$dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A removed stack containing an unrelated resource was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^stack group delete ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "An unsafe stack was deleted." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Refuse a stale binding snapshot before applying a web app stack.
cat > "$dir/template.json" <<'JSON'
{"resources":[{"type":"Microsoft.App/containerApps","name":"[parameters('appName')]"}]}
JSON
cat > "$dir/parameters.json" <<'JSON'
{"parameters":{"appName":{"value":"ca-pd-mortgage-staff-web"},"environmentId":{"value":"/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/managedEnvironments/cae-pd-mortgage-prototype"},"imageRef":{"value":"test.azurecr.io/mortgages-staff-web:latest"},"appTags":{"value":{"application":"pd-mortgages-demo","managedBy":"bicep"}},"customDomains":{"value":[]}}}
JSON
web_domains='[{"name":"staff.example","bindingType":"SniEnabled","certificateId":"/certificate"}]'
: > "$TEST_LOG"
if TEST_APPS='[{"name":"ca-pd-mortgage-staff-web"}]' TEST_DOMAINS="$web_domains" \
  STACK_SERVICE=staff-web STACK_IMAGE=test.azurecr.io/mortgages-staff-web:latest \
  STACK_ACTION=apply ALLOW_CREATE=true bash infra/deployment/app-stack.sh > "$dir/output" 2>&1; then
  echo "Accepted stale custom-domain parameters." >&2; exit 1
fi
if grep -q '^stack group create ' "$TEST_LOG"; then
  echo "Applied a stack with stale custom domains." >&2; exit 1
fi
jq --argjson domains "$web_domains" '.parameters.customDomains.value = $domains' "$dir/parameters.json" > "$dir/output"
mv "$dir/output" "$dir/parameters.json"
TEST_APPS='[{"name":"ca-pd-mortgage-staff-web"}]' TEST_DOMAINS="$web_domains" \
  TEST_STACK="$(stack_json staff-web "$group/providers/Microsoft.App/containerApps/ca-pd-mortgage-staff-web" "$fingerprint")" \
  STACK_SERVICE=staff-web STACK_IMAGE=test.azurecr.io/mortgages-staff-web:latest \
  STACK_ACTION=apply ALLOW_CREATE=true bash infra/deployment/app-stack.sh > "$dir/output"
grep -q '^stack group create ' "$TEST_LOG"

# Report the test result or a focused failure reason to the test runner.
echo "Application stack tests passed."
