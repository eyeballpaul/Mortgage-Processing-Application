#!/usr/bin/env bash
# Set up or exercise the behavior covered by this regression test.
set -euo pipefail
# Exercise foundation/app parameter discovery, private output permissions and input validation.
# Set up or exercise the behavior covered by this regression test.
cd "$(dirname "$0")/../.."
# Configure the test inputs or expected state for the scenario under test.
dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-parameters-test.XXXXXXXX")"
# Set up or clean the isolated resources required by this test scenario.
trap 'rm -f -- "$dir/az" "$dir/log" "$dir/output" "$dir/parameters.json"; rmdir "$dir"' EXIT

# Prepare the fixture or captured output used by the following regression checks.
cat > "$dir/az" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$TEST_LOG"
case "$*" in
  "account show "*) echo sub ;;
  "group show "*) echo '{"id":"/subscriptions/sub/resourceGroups/rg","location":"uksouth"}' ;;
  "ad sp show "*) echo 11111111-1111-1111-1111-111111111111 ;;
  "sql server list "*)
    if [[ "${TEST_SQL_MISSING:-false}" == true ]]; then echo '[]'; else echo '[{"name":"sql"}]'; fi ;;
  "acr show "*) echo "${TEST_REGISTRY-test.azurecr.io}" ;;
  "identity list "*)
    if [[ "${TEST_BAD_IDENTITY:-false}" == true ]]; then
      echo '[{"name":"mortgage-demo-env-pull","id":"/outside","clientId":"client"}]'
    elif [[ "${TEST_BAD_IDENTITY:-false}" == mismatch ]]; then
      echo '[{"name":"mortgage-demo-env-pull","id":"/subscriptions/sub/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/other","clientId":"client"}]'
    else
      jq -cn '["pull","mortgages","products","customer-sessions","bootstrap","staff","notifications","notifications-scaler","outbox-publisher"] |
        map({name:("mortgage-demo-env-" + .),id:("/subscriptions/sub/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/mortgage-demo-env-" + .),clientId:"client"})'
    fi ;;
  "sql server show "*) echo '{"fullyQualifiedDomainName":"sql.database.windows.net"}' ;;
  "servicebus namespace list "*) echo '[{"name":"mortgage-sb-123456789abcd","serviceBusEndpoint":"https://sb.servicebus.windows.net:443/"}]' ;;
  "containerapp list "*)
    if [[ "${TEST_WEB_DOMAIN:-false}" == true ]]; then
      echo '[{"name":"ca-pd-mortgage-staff-web"}]'
    elif [[ "${STACK_TARGET:-}" == outbox-publisher ]]; then
      echo '[{"name":"ca-pd-mortgage-outbox-publisher"}]'
    else
      echo '[{"name":"ca-pd-mortgage-eligibility-api"}]'
    fi ;;
  "containerapp job list "*) echo '[{"name":"job-pd-mortgage-db-bootstrap"}]' ;;
  "containerapp job show "*) echo '{"tags":{"application":"pd-mortgages-demo","managedBy":"bicep"}}' ;;
  "containerapp env show "*)
    echo '{"id":"/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/managedEnvironments/cae-pd-mortgage-prototype","defaultDomain":"env.azurecontainerapps.io"}' ;;
  "containerapp show "*)
    if [[ "$*" == *"--query properties.configuration.ingress.fqdn"* ]]; then echo app.internal.example
    elif [[ "$*" == *"--query {id:id,environmentId:"* ]]; then
      jq -cn --arg host "${TEST_CUSTOMER_HOST:-ca-pd-mortgage-customer-web.env.azurecontainerapps.io}" \
        '{id:"/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/containerApps/ca-pd-mortgage-customer-web",environmentId:"/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/managedEnvironments/cae-pd-mortgage-prototype",external:true,fqdn:$host}'
    elif [[ "${TEST_WEB_DOMAIN:-false}" == true ]]; then
      echo '{"tags":{"application":"pd-mortgages-demo","managedBy":"bicep"},"properties":{"configuration":{"ingress":{"customDomains":[{"name":"staff.example.com","bindingType":"SniEnabled","certificateId":"/certificates/staff"}]}}}}'
    else echo '{"tags":{"application":"pd-mortgages-demo","managedBy":"bicep"}}'; fi ;;
  "bicep build "*)
    if [[ -n "${TEST_REAL_TEMPLATES:-}" ]]; then
      file="$4"
      name="${file##*/}"
      name="${name%.bicep}-deployment"
      if [[ "$name" == foundation-deployment ]]; then name=mortgage-foundation-deployment; fi
      jq -er --arg name "$name" '.template | fromjson | .resources[] |
        select(.name == $name) | .properties.template' "$TEST_REAL_TEMPLATES"
    elif [[ "$*" == *"infra/foundation.bicep"* ]]; then
      echo '{"parameters":{"location":{"type":"string"},"containerRegistryName":{"type":"string"},"containerAppEnvironmentName":{"type":"string"},"sqlServerName":{"type":"string"},"documentStorageAccountName":{"type":"string"},"pipelinePrincipalId":{"type":"string"},"pipelinePrincipalType":{"type":"string"},"createSqlServer":{"type":"bool"},"deployAlerts":{"type":"bool"},"alertEmail":{"type":"string","defaultValue":""}}}'
    elif [[ "$*" == *"infra/apps/mortgages-web.bicep"* ]]; then
      echo '{"parameters":{"environmentId":{"type":"string"},"operatorHealthKey":{"type":"secureString","defaultValue":""},"customerIdentityTenantId":{"type":"string","defaultValue":""},"customerIdentityClientId":{"type":"string","defaultValue":""},"customerIdentityInstance":{"type":"string","defaultValue":""},"customerIdentityClientSecret":{"type":"secureString","defaultValue":""}}}'
    elif [[ "$*" == *"infra/apps/mortgage-api.bicep"* ]]; then
      echo '{"parameters":{"customerIdentityTenantId":{"type":"string","defaultValue":""},"demoCustomerObjectId":{"type":"string","defaultValue":""}}}'
    else
      echo '{"parameters":{"name":{"type":"string"},"location":{"type":"string"},"environmentId":{"type":"string"},"environmentName":{"type":"string"},"pullIdentityId":{"type":"string"},"registryServer":{"type":"string"},"imageTag":{"type":"string"},"imageRef":{"type":"string","defaultValue":""},"customDomains":{"type":"array","defaultValue":[]},"deploymentMode":{"type":"string","defaultValue":"cold"},"tags":{"type":"object"},"otlpEndpoint":{"type":"string"},"otlpProtocol":{"type":"string"},"eligibilityServiceApiKey":{"type":"secureString"},"customerWebFqdn":{"type":"string","defaultValue":""},"operatorHealthKey":{"type":"secureString","defaultValue":""},"notificationsMode":{"type":"string","defaultValue":"simulation"},"resendKeyVaultSecretUri":{"type":"string","defaultValue":""},"resendFrom":{"type":"string","defaultValue":""},"resendRecipient":{"type":"secureString","defaultValue":""},"resendDailyLimit":{"type":"int","defaultValue":10}}}'
    fi ;;
  *) echo "Unexpected Azure command: $*" >&2; exit 1 ;;
esac
MOCK
# Set up or clean the isolated resources required by this test scenario.
chmod +x "$dir/az"
# Configure the test inputs or expected state for the scenario under test.
export PATH="$dir:$PATH" TEST_LOG="$dir/log"
# Configure the test inputs or expected state for the scenario under test.
export AZURE_SUBSCRIPTION_ID=sub AZURE_RESOURCE_GROUP=rg AZURE_CONTAINER_REGISTRY=test
# Configure the test inputs or expected state for the scenario under test.
export AZURE_SQL_SERVER=sql AZURE_STORAGE_ACCOUNT=storage AZURE_CLIENT_ID=client
# Configure the test inputs or expected state for the scenario under test.
export MORTGAGE_API_CLIENT_ID=api STAFF_CLIENT_ID=staff STAFF_CLIENT_SECRET=staff-secret
# Configure the test inputs or expected state for the scenario under test.
export PRODUCTS_API_KEY=products-secret ELIGIBILITY_API_KEY=eligibility-secret
# Configure the test inputs or expected state for the scenario under test.
export STACK_PARAMETERS="$dir/parameters.json"

# The SQL server is created only when absent; foundation parameters include required alerts.
# Configure the test inputs or expected state for the scenario under test.
STACK_TARGET=foundation bash infra/deployment/stack-parameters.sh > "$dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '.parameters.createSqlServer.value == false and .parameters.deployAlerts.value == true and
  .parameters.pipelinePrincipalId.value == "11111111-1111-1111-1111-111111111111"' "$STACK_PARAMETERS" >/dev/null
# Configure the test inputs or expected state for the scenario under test.
TEST_SQL_MISSING=true STACK_TARGET=foundation bash infra/deployment/stack-parameters.sh > "$dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '.parameters.createSqlServer.value == true' "$STACK_PARAMETERS" >/dev/null

# App parameters include resolved identities and dependencies, with mode-0600 output and no logged secrets.
# Set up or clean the isolated resources required by this test scenario.
chmod 644 "$STACK_PARAMETERS"
# Configure the test inputs or expected state for the scenario under test.
OTLP_PROTOCOL='' STACK_TARGET=eligibility-api STACK_IMAGE=test.azurecr.io/eligibility-api:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
python3 -c 'import os, stat; assert stat.S_IMODE(os.stat(os.environ["STACK_PARAMETERS"]).st_mode) == 0o600'
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '.parameters.name.value == "ca-pd-mortgage-eligibility-api" and .parameters.otlpEndpoint.value == "" and
  .parameters.deploymentMode.value == "cold" and
  .parameters.otlpProtocol.value == "grpc" and
  .parameters.eligibilityServiceApiKey.value == "eligibility-secret" and
  .parameters.environmentId.value == "/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/managedEnvironments/cae-pd-mortgage-prototype" and
  (.parameters.pullIdentityId.value | endswith("/mortgage-demo-env-pull"))' "$STACK_PARAMETERS" >/dev/null
DEPLOYMENT_MODE=warm STACK_TARGET=eligibility-api STACK_IMAGE=test.azurecr.io/eligibility-api:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output"
jq -e '.parameters.deploymentMode.value == "warm"' "$STACK_PARAMETERS" >/dev/null
if DEPLOYMENT_MODE=invalid STACK_TARGET=eligibility-api STACK_IMAGE=test.azurecr.io/eligibility-api:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output" 2>&1; then
  echo "Invalid deployment mode was accepted." >&2
  exit 1
fi
grep -q 'DEPLOYMENT_MODE must be cold or warm' "$dir/output"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q 'staff-secret\|products-secret\|eligibility-secret' "$TEST_LOG" "$dir/output"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Secret values appeared in command logs." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Reject malformed or out-of-scope identity listings and missing required registry configuration.
# Set up or exercise the behavior covered by this regression test.
for bad_identity in true mismatch; do
  # Check the expected outcome or safety condition for this regression scenario.
  if TEST_BAD_IDENTITY="$bad_identity" STACK_TARGET=eligibility-api STACK_IMAGE=test.azurecr.io/eligibility-api:latest \
    bash infra/deployment/stack-parameters.sh > "$dir/output" 2>&1; then
    # Report the test result or a focused failure reason to the test runner.
    echo "An invalid identity was accepted." >&2;
      # Fail this scenario immediately when its expected safety property is violated.
      exit 1
  fi
done
# Check the expected outcome or safety condition for this regression scenario.
if TEST_REGISTRY='' STACK_TARGET=eligibility-api STACK_IMAGE=test.azurecr.io/eligibility-api:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "An empty required registry was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '.parameters.registryServer.value == "test.azurecr.io"' "$STACK_PARAMETERS" >/dev/null

# Web apps, APIs and the bootstrap job share the single Container Apps environment.
TEST_WEB_DOMAIN=true STACK_TARGET=staff-web STACK_IMAGE=test.azurecr.io/staff-web:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output"
jq -e '.parameters.customDomains.value == [{"name":"staff.example.com","bindingType":"SniEnabled","certificateId":"/certificates/staff"}]' "$STACK_PARAMETERS" >/dev/null
OPERATOR_HEALTH_KEY=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef \
  STACK_TARGET=staff-web STACK_IMAGE=test.azurecr.io/staff-web:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output"
jq -e '.parameters.customerWebFqdn.value == "ca-pd-mortgage-customer-web.env.azurecontainerapps.io" and
  .parameters.operatorHealthKey.value == "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"' "$STACK_PARAMETERS" >/dev/null
if TEST_CUSTOMER_HOST=foreign.env.azurecontainerapps.io \
  OPERATOR_HEALTH_KEY=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef \
  STACK_TARGET=staff-web STACK_IMAGE=test.azurecr.io/staff-web:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output" 2>&1; then
  echo "Accepted an unverified customer hostname." >&2
  exit 1
fi
if OPERATOR_HEALTH_KEY=invalid STACK_TARGET=staff-web STACK_IMAGE=test.azurecr.io/staff-web:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output" 2>&1; then
  echo "Accepted an invalid staff operator key." >&2
  exit 1
fi

# Reject bindings that cannot be safely preserved.
source infra/deployment/custom-domain-bindings.sh
if custom_domain_bindings <<< '{"properties":{"configuration":{"ingress":{"customDomains":[{"name":"staff.example","bindingType":"SniEnabled"}]}}}}' > "$dir/output" 2>&1; then
  echo "Accepted a TLS binding without its certificate." >&2
  exit 1
fi

# Configure the test inputs or expected state for the scenario under test.
STACK_TARGET=mortgages-web STACK_IMAGE=test.azurecr.io/mortgages-web:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output"
if CUSTOMER_IDENTITY_TENANT_ID=tenant STACK_TARGET=mortgages-web STACK_IMAGE=test.azurecr.io/mortgages-web:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output" 2>&1; then
  echo "Partial customer identity settings were accepted." >&2
  exit 1
fi
grep -q 'Configure all four CUSTOMER_IDENTITY settings' "$dir/output"
if PROTOTYPE_DEMO_CUSTOMER_OBJECT_ID=invalid STACK_TARGET=mortgage-api STACK_IMAGE=test.azurecr.io/mortgages-api:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output" 2>&1; then
  echo "Invalid demo customer settings were accepted." >&2
  exit 1
fi
grep -q 'Demo customer seeding requires valid' "$dir/output"
CUSTOMER_IDENTITY_TENANT_ID=aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa \
  PROTOTYPE_DEMO_CUSTOMER_OBJECT_ID=bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb \
  STACK_TARGET=mortgage-api STACK_IMAGE=test.azurecr.io/mortgages-api:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output"
jq -e '.parameters.customerIdentityTenantId.value == "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa" and
  .parameters.demoCustomerObjectId.value == "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"' "$STACK_PARAMETERS" >/dev/null
CUSTOMER_IDENTITY_TENANT_ID=tenant CUSTOMER_IDENTITY_CLIENT_ID=client \
  CUSTOMER_IDENTITY_INSTANCE=https://example.ciamlogin.com/ CUSTOMER_IDENTITY_CLIENT_SECRET=customer-test-secret \
  STACK_TARGET=mortgages-web STACK_IMAGE=test.azurecr.io/mortgages-web:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output"
jq -e '.parameters.customerIdentityTenantId.value == "tenant" and
  .parameters.customerIdentityClientId.value == "client" and
  .parameters.customerIdentityInstance.value == "https://example.ciamlogin.com/" and
  .parameters.customerIdentityClientSecret.value == "customer-test-secret"' "$STACK_PARAMETERS" >/dev/null
if grep -q 'customer-test-secret' "$TEST_LOG" "$dir/output"; then
  echo "Customer identity secret appeared in command logs." >&2
  exit 1
fi
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '.parameters.environmentId.value == "/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/managedEnvironments/cae-pd-mortgage-prototype"' "$STACK_PARAMETERS" >/dev/null
OPERATOR_HEALTH_KEY=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef \
  STACK_TARGET=mortgages-web STACK_IMAGE=test.azurecr.io/mortgages-web:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output"
jq -e '.parameters.operatorHealthKey.value == "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"' "$STACK_PARAMETERS" >/dev/null
if grep -q '0123456789abcdef0123456789abcdef' "$TEST_LOG" "$dir/output"; then
  echo "Operator key appeared in command logs." >&2
  exit 1
fi
if OPERATOR_HEALTH_KEY=invalid STACK_TARGET=mortgages-web STACK_IMAGE=test.azurecr.io/mortgages-web:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output" 2>&1; then
  echo "Invalid operator key was accepted." >&2
  exit 1
fi
NOTIFICATIONS_MODE=resend RESEND_VAULT_NAME=demovault RESEND_FROM=sender@example.com \
  RESEND_RECIPIENT=demo@example.com RESEND_DAILY_LIMIT=4 \
  STACK_TARGET=notifications-worker STACK_IMAGE=test.azurecr.io/notifications-worker:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output"
jq -e '.parameters.notificationsMode.value == "resend" and .parameters.resendDailyLimit.value == 4 and
  .parameters.resendKeyVaultSecretUri.value == "https://demovault.vault.azure.net/secrets/resend-api-key" and
  .parameters.resendRecipient.value == "demo@example.com"' "$STACK_PARAMETERS" >/dev/null
if grep -q 'demo@example.com' "$TEST_LOG" "$dir/output"; then
  echo "The Resend demo recipient appeared in command logs." >&2
  exit 1
fi
NOTIFICATIONS_MODE=simulation RESEND_VAULT_NAME=demovault RESEND_RECIPIENT=demo@example.com \
  STACK_TARGET=notifications-worker STACK_IMAGE=test.azurecr.io/notifications-worker:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output"
jq -e '.parameters.notificationsMode.value == "simulation" and
  .parameters.resendKeyVaultSecretUri.value == "https://demovault.vault.azure.net/secrets/resend-api-key"' \
  "$STACK_PARAMETERS" >/dev/null
for bad_limit in 0 101 invalid; do
  if NOTIFICATIONS_MODE=resend RESEND_VAULT_NAME=demovault RESEND_FROM=sender@example.com \
    RESEND_RECIPIENT=demo@example.com RESEND_DAILY_LIMIT="$bad_limit" \
    STACK_TARGET=notifications-worker STACK_IMAGE=test.azurecr.io/notifications-worker:latest \
    bash infra/deployment/stack-parameters.sh > "$dir/output" 2>&1; then
    echo "Invalid Resend daily limit was accepted." >&2
    exit 1
  fi
done
if NOTIFICATIONS_MODE=resend RESEND_VAULT_NAME=invalid--vault RESEND_FROM=sender@example.com \
  RESEND_RECIPIENT=demo@example.com STACK_TARGET=notifications-worker \
  STACK_IMAGE=test.azurecr.io/notifications-worker:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output" 2>&1; then
  echo "Invalid Resend vault name was accepted." >&2
  exit 1
fi
# Configure the test inputs or expected state for the scenario under test.
STACK_TARGET=database-bootstrap STACK_IMAGE=test.azurecr.io/database-bootstrap:latest \
  bash infra/deployment/stack-parameters.sh > "$dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '.parameters.environmentId.value == "/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/managedEnvironments/cae-pd-mortgage-prototype" and
  .parameters.environmentName.value == "cae-pd-mortgage-prototype"' "$STACK_PARAMETERS" >/dev/null
# Optional integration pass confirms every checked-in template can be parameterized.
# Check the expected outcome or safety condition for this regression scenario.
if [[ -n "${TEST_REAL_TEMPLATES:-}" ]]; then
  # Set up or exercise the behavior covered by this regression test.
  for target in foundation database-bootstrap outbox-publisher products-api eligibility-api mortgage-api notifications-worker mortgages-web staff-web; do
    # Configure the test inputs or expected state for the scenario under test.
    STACK_TARGET="$target" STACK_IMAGE=test.azurecr.io/example:latest \
      bash infra/deployment/stack-parameters.sh > "$dir/output"
    # Verify the resulting state and ensure this regression scenario behaves as expected.
    jq -e '.parameters | type == "object"' "$STACK_PARAMETERS" >/dev/null
  done
  AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT=retained-ai AZURE_TRAINING_STORAGE_ACCOUNT=training1234 \
    AZURE_SERVICE_BUS_NAMESPACE=sb-pd-mortgage-prototype-1234 STACK_TARGET=foundation \
    bash infra/deployment/stack-parameters.sh > "$dir/output"
  jq -e '.parameters.documentAnalysisName.value == "retained-ai" and
    .parameters.documentTrainingStorageName.value == "training1234" and
    .parameters.serviceBusNamespaceName.value == "sb-pd-mortgage-prototype-1234"' "$STACK_PARAMETERS" >/dev/null
  AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT=retained-ai STACK_TARGET=mortgage-api \
    STACK_IMAGE=test.azurecr.io/example:latest bash infra/deployment/stack-parameters.sh > "$dir/output"
  jq -e '.parameters.documentAnalysisEndpoint.value == "https://retained-ai.cognitiveservices.azure.com/"' "$STACK_PARAMETERS" >/dev/null
  for mode in cold warm; do
    for target in products-api eligibility-api mortgage-api mortgages-web staff-web; do
      DEPLOYMENT_MODE="$mode" STACK_TARGET="$target" STACK_IMAGE=test.azurecr.io/example:latest \
        bash infra/deployment/stack-parameters.sh > "$dir/output"
      jq -e --arg mode "$mode" '.parameters.deploymentMode.value == $mode' "$STACK_PARAMETERS" >/dev/null
    done
  done
fi
# Report the test result or a focused failure reason to the test runner.
echo "Stack parameter tests passed."
