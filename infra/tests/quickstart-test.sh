#!/usr/bin/env bash
# Set up or exercise the behavior covered by this regression test.
set -euo pipefail
# Mock Azure, Graph and GitHub to cover interactive, configured and unattended quickstart modes.

# Configure the test inputs or expected state for the scenario under test.
root="$(cd "$(dirname "$0")/../.." && pwd)"
# Configure the test inputs or expected state for the scenario under test.
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-quickstart-test.XXXXXXXX")"
# Set up or clean the isolated resources required by this test scenario.
trap 'rm -f -- "$test_dir/az" "$test_dir/gh" "$test_dir/git" "$test_dir/curl" "$test_dir/sleep" "$test_dir/python3" "$test_dir/log" "$test_dir/output" "$test_dir/roles" "$test_dir/staff" "$test_dir/setup.json" "$test_dir/mode" "$test_dir/manifest.json" "$test_dir/execution"; rmdir "$test_dir"' EXIT

# Prepare the fixture or captured output used by the following regression checks.
cat > "$test_dir/az" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$TEST_LOG"
case "$*" in
  "containerapp job execution show --help") exit 0 ;;
  "account show --output none") exit 0 ;;
  "account show --query name --output tsv") echo "Test subscription" ;;
  "account show --query id --output tsv") echo "subscription-id" ;;
  "account show --query tenantId --output tsv") echo "tenant-id" ;;
  "ad signed-in-user show --query id --output tsv") echo "user-id" ;;
  "group exists --name test-rg --output tsv") echo "${TEST_GROUP_EXISTS:-true}" ;;
  "resource list --resource-group test-rg --resource-type Microsoft.ContainerRegistry/registries "*) echo '[{"name":"registryname"}]' ;;
  "acr show "*) echo registry.example ;;
  "acr repository show "*) echo "${TEST_IMAGE_DIGEST:-sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa}" ;;
  "group show --name test-rg --query id --output tsv") echo /subscriptions/subscription-id/resourceGroups/test-rg ;;
  "group show --name test-rg --output json")
    jq -cn --arg mode "$(cat "$TEST_STATE/mode")" \
      '{id:"/subscriptions/subscription-id/resourceGroups/test-rg",tags:{"pd-deployment-mode":$mode}}' ;;
  "tag update --resource-id /subscriptions/subscription-id/resourceGroups/test-rg "*)
    for arg in "$@"; do
      case "$arg" in pd-deployment-mode=*) printf '%s' "${arg#*=}" > "$TEST_STATE/mode" ;; esac
    done ;;
  "group show --name test-rg --query location --output tsv") echo uksouth ;;
  "group create --name test-rg --location uksouth --output none") exit 0 ;;
  "containerapp list --resource-group test-rg --output json")
    if [[ "${TEST_WEB_DOMAIN:-false}" == true ]]; then
      echo '[{"name":"ca-pd-mortgage-staff-web","properties":{"template":{"scale":{"minReplicas":0,"maxReplicas":1}}}}]'
    elif [[ "${TEST_LEGACY_APP:-false}" == true ]]; then
      echo '[{"name":"mortgage-api","properties":{"template":{"containers":[{"env":[]}]}}}]'
    else
      echo '[]'
    fi ;;
  "containerapp show --resource-group test-rg --name mortgage-api --output json")
    echo '{"properties":{"managedEnvironmentId":"/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.App/managedEnvironments/mortgage-demo-env"}}' ;;
  "containerapp show --resource-group test-rg --name ca-pd-mortgage-staff-web --output json")
    echo '{"properties":{"configuration":{"ingress":{"customDomains":[{"name":"staff.example.com","bindingType":"SniEnabled","certificateId":"/certificates/staff"}]}}}}' ;;
  "containerapp job list --resource-group test-rg --output json")
    if [[ "${TEST_LEGACY_PUBLISHER_JOB:-false}" == true ]]; then
      echo '[{"name":"mortgage-demo-env-outbox-publisher"}]'
    else
      echo '[]'
    fi ;;
  "sql server list --resource-group test-rg --output json")
    if [[ "${TEST_EXISTING_SERVER:-false}" == "true" ]]; then
      echo '[{"name":"sql-server"}]'
    else
      echo '[]'
    fi ;;
  "ad sp show --id api-client --output json")
    echo '{"id":"api-principal","appRoles":[{"value":"MortgageCustomer","isEnabled":true,"allowedMemberTypes":["Application"],"id":"role-id"}]}' ;;
  "ad sp show --id customer-client --output none") exit 0 ;;
  "ad sp show --id github-client --query id --output tsv") echo github-principal ;;
  "identity show --name mortgage-demo-env-"*)
    if [[ "${TEST_MISSING_IDENTITY:-false}" == true ]]; then exit 1; fi
    if [[ "$*" == *"mortgage-demo-env-customer-sessions"* ]]; then
      echo '{"principalId":"customer-principal","clientId":"customer-client"}'
    else
      echo '{"principalId":"other-principal","clientId":"other-client"}'
    fi ;;
  "ad app show --id staff-client --output json") cat "$TEST_STATE/staff" ;;
  "deployment group create "*)
    for arg in "$@"; do
      if [[ "$arg" == @* ]]; then
        parameter_file="${arg#@}"
        jq -e --arg principal "${TEST_EXPECTED_PRINCIPAL:-user-id}" --arg type "${TEST_EXPECTED_TYPE:-User}" \
          '.parameters.pipelinePrincipalId.value == $principal and
          .parameters.pipelinePrincipalType.value == $type and
          .parameters.mortgageApiClientId.value == "api-client" and
          .parameters.containerAppEnvironmentName.value == "cae-pd-mortgage-prototype" and
          .parameters.staffClientId.value == "staff-client" and
          .parameters.staffClientSecret.value == "staff-secret" and
          .parameters.productServiceApiKey.value == "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" and
          .parameters.deploymentMode.value == (env.DEPLOYMENT_MODE // "cold")' \
          "$parameter_file" > /dev/null
        if [[ "${TEST_EXPECT_CUSTOMER:-false}" == true ]]; then
          jq -e '.parameters.customerIdentityTenantId.value == "tenant" and
            .parameters.customerIdentityClientId.value == "customer-client" and
            .parameters.customerIdentityInstance.value == "https://example.ciamlogin.com/" and
            .parameters.customerIdentityClientSecret.value == "customer-test-secret"' "$parameter_file" >/dev/null
        fi
        if [[ "${TEST_EXPECT_DEMO_CUSTOMER:-false}" == true ]]; then
          jq -e '.parameters.demoCustomerObjectId.value == "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"' "$parameter_file" >/dev/null
        fi
        if [[ "${CREATE_IMMUTABLE_IMAGES:-false}" == true && ( "$*" == *"deployBootstrap=true"* || "$*" == *"deployApps=true"* ) ]]; then
          jq -e '.parameters.imageRefs.value as $refs |
            ({"database-bootstrap":"database-bootstrap","products-api":"products-api",
              "eligibility-api":"eligibility-api","mortgage-api":"mortgages-api",
              "notifications-worker":"notifications-worker","outbox-publisher":"outbox-publisher",
              "mortgages-web":"mortgages-web","staff-web":"mortgages-staff-web"}) as $repos |
            ($refs | keys) == ($repos | keys) and
            all($repos | to_entries[]; $refs[.key] == ("registry.example/" + .value + "@sha256:" + ("a" * 64)))' \
            "$parameter_file" >/dev/null
        fi
        if [[ "$*" == *"deployApps=true"* && "${TEST_WEB_DOMAIN:-false}" == true ]]; then
          jq -e '.parameters.staffCustomDomains.value == [{"name":"staff.example.com","bindingType":"SniEnabled","certificateId":"/certificates/staff"}] and .parameters.customerCustomDomains.value == []' "$parameter_file" >/dev/null
        fi
      fi
    done
    if [[ -n "${TEST_DEPLOY_FAILURE_NAME:-}" && "$*" == *"--name $TEST_DEPLOY_FAILURE_NAME "* ]]; then
      attempts="$(grep -c "^deployment group create --name $TEST_DEPLOY_FAILURE_NAME " "$TEST_LOG")"
      if (( attempts <= ${TEST_DEPLOY_FAILURE_COUNT:-1} )); then
        echo "Bicep warning: test warning" >&2
        case "${TEST_DEPLOY_FAILURE_KIND:-conflict}" in
          conflict)
            echo 'ERROR: {"error":{"code":"DeploymentFailed","details":[{"code":"ResourceDeploymentFailure","details":[{"code":"DeploymentFailed","details":[{"code":"ResourceDeploymentFailure","details":[{"code":"ConflictingDatabaseOperation"}]},{"code":"ResourceDeploymentFailure","details":[{"code":"ConflictingDatabaseOperation"}]}]}]}]}}' >&2 ;;
          mixed)
            echo 'ERROR: {"error":{"code":"DeploymentFailed","details":[{"code":"ConflictingDatabaseOperation"},{"code":"AuthorizationFailed"}]}}' >&2 ;;
          other)
            echo 'ERROR: {"error":{"code":"DeploymentFailed","details":[{"code":"AuthorizationFailed"}]}}' >&2 ;;
          nested-other)
            echo 'ERROR: {"error":{"code":"ConflictingDatabaseOperation","innererror":{"code":"AuthorizationFailed"}}}' >&2 ;;
          ai|ai-foreign|ai-mixed|ai-sibling|ai-create)
            target="/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.CognitiveServices/accounts/${AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT:-storageaccount-ai}"
            if [[ "$TEST_DEPLOY_FAILURE_KIND" == ai-foreign ]]; then target="${target}-other"; fi
            message="Failed to Update the resource. Provisioning state: failed"
            if [[ "$TEST_DEPLOY_FAILURE_KIND" == ai-create ]]; then message="Failed to Create the resource. Provisioning state: failed"; fi
            error="$(jq -cn --arg target "$target" --arg message "$message" --arg kind "$TEST_DEPLOY_FAILURE_KIND" '
              {error:{code:"DeploymentFailed",details:([{code:"ResourceDeploymentFailure",details:[
                {code:"DeploymentFailed",details:[{code:"ResourceDeploymentFailure",target:$target,details:[
                  {code:"OperationError",message:$message,details:[{code:"InternalServerError",message:"Provisioning failed."}]}
                ]}]}
              ]} + (if $kind == "ai-mixed" then {innererror:{code:"AuthorizationFailed"}} else {} end)] +
                (if $kind == "ai-sibling" then [{code:"AuthorizationFailed"}] else [] end))}}')"
            echo "ERROR: $error" >&2 ;;
          invalid) echo 'ERROR: not JSON' >&2 ;;
          multiple) printf '%s\n' 'ERROR: {"error":{"code":"AuthorizationFailed"}}' '{"error":{"code":"ConflictingDatabaseOperation"}}' >&2 ;;
        esac
        exit 43
      fi
    fi
    if [[ "$*" == *"deployApps=true"* && "${TEST_JOB_STATUS:-Succeeded}" != "Succeeded" ]]; then
      echo "Apps deployed after bootstrap failure" >&2
      exit 1
    fi ;;
  *"properties.outputs.customerSessionsIdentityPrincipalId.value"*) echo customer-principal ;;
  *"properties.outputs.customerSessionsIdentityClientId.value"*) echo customer-client ;;
  *"properties.outputs.mortgagesIdentityPrincipalId.value"*) echo 11111111-2222-3333-4444-555555555555 ;;
  *"properties.outputs.outboxPublisherIdentityPrincipalId.value"*) echo 22222222-3333-4444-5555-666666666666 ;;
  *"properties.outputs.notificationsIdentityPrincipalId.value"*) echo 33333333-4444-5555-6666-777777777777 ;;
  *"properties.outputs.notificationQueueId.value"*) echo /subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.ServiceBus/namespaces/test-sb/queues/queue-submission-notifications ;;
  *"properties.outputs.databaseBootstrapJobName.value"*) echo bootstrap-job ;;
  *"properties.outputs.mortgagesWebUrl.value"*) echo https://customer.example ;;
  *"properties.outputs.staffWebUrl.value"*) echo https://staff.example ;;
  "rest --method get "*)
    if [[ "${TEST_AUTOMATED_ASSIGNMENT:-false}" == true ]]; then
      echo '{"value":[{"resourceId":"api-principal","appRoleId":"role-id"}]}'
    else
      echo '{"value":[]}'
    fi ;;
  "rest --method post "*) exit 0 ;;
  "rest --method patch "*)
    if [[ "${TEST_FAIL_PATCH:-false}" == true ]]; then exit 1; fi
    if [[ "${TEST_SKIP_PATCH:-false}" == true ]]; then exit 0; fi
    while [[ $# -gt 0 ]]; do
      if [[ "$1" == --body ]]; then body="$2"; break; fi
      shift
    done
    jq -e '.web.homePageUrl == "https://existing.example" and .web.implicitGrantSettings.enableIdTokenIssuance == true and (.web | has("redirectUriSettings") | not) and
      (.web.redirectUris | index("https://localhost:7241/signin-oidc") != null and index("https://staff.example/signin-oidc") != null and index("https://staff.example/signout-callback-oidc") != null)' <<< "$body" >/dev/null
    jq --argjson body "$body" '.web = ($body.web + {redirectUriSettings: [$body.web.redirectUris[] | {uri: ., index: null}]})' "$TEST_STATE/staff" > "$TEST_STATE/staff.new"
    mv "$TEST_STATE/staff.new" "$TEST_STATE/staff" ;;
  "role assignment list --assignee-object-id "*) echo '[]' ;;
  "role assignment list "*) cat "$TEST_STATE/roles" ;;
  "role assignment create "*)
    if [[ "${TEST_FAIL_ROLE:-false}" == true ]]; then exit 1; fi
    role="" scope="" condition=""
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --role) role="$2"; shift ;;
        --scope) scope="$2"; shift ;;
        --condition) condition="$2"; shift ;;
      esac
      shift
    done
    if [[ "$role" == Contributor ]]; then
      jq --arg scope "$scope" '. + [{scope:$scope,roleDefinitionName:"Contributor",roleDefinitionId:"/roles/contributor",condition:null}]' "$TEST_STATE/roles" > "$TEST_STATE/roles.new"
    else
      jq --arg scope "$scope" --arg role "$role" --arg condition "$condition" \
        '. + [{scope:$scope,roleDefinitionName:"Role Based Access Control Administrator",roleDefinitionId:("/roles/" + $role),condition:$condition,conditionVersion:"2.0"}]' "$TEST_STATE/roles" > "$TEST_STATE/roles.new"
    fi
    mv "$TEST_STATE/roles.new" "$TEST_STATE/roles" ;;
  "acr build "*) [[ "${TEST_FAIL_IMAGE_BUILD:-false}" != true ]] ;;
  "containerapp job start "*) echo job-execution ;;
  "containerapp job execution show "*) echo "${TEST_JOB_STATUS:-Succeeded}" ;;
  *) echo "Unexpected az invocation: $*" >&2; exit 1 ;;
esac
MOCK
# Prepare the fixture or captured output used by the following regression checks.
cat > "$test_dir/gh" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "gh $*" >> "$TEST_LOG"
case "$*" in
  "auth status --hostname github.com") exit 0 ;;
  "repo view owner/repo --json nameWithOwner --jq .nameWithOwner") echo owner/repo ;;
  "variable get AZURE_CLIENT_ID --repo owner/repo") echo github-client ;;
  "variable get AZURE_TENANT_ID --repo owner/repo") echo "${TEST_GITHUB_TENANT:-tenant-id}" ;;
  "variable set "*)
    if [[ "${TEST_FAIL_GH:-false}" == true ]]; then exit 1; fi ;;
  *) echo "Unexpected gh invocation: $*" >&2; exit 1 ;;
esac
MOCK
# Prepare the fixture or captured output used by the following regression checks.
cat > "$test_dir/curl" <<'MOCK'
#!/usr/bin/env bash
echo "curl $*" >> "$TEST_LOG"
MOCK
# Prepare the fixture or captured output used by the following regression checks.
cat > "$test_dir/sleep" <<'MOCK'
#!/usr/bin/env bash
exit 0
MOCK
cat > "$test_dir/python3" <<'MOCK'
#!/usr/bin/env bash
echo "python3 $*" >> "$TEST_LOG"
if [[ "$1" == -c ]]; then echo 1234; exit 0; fi
[[ "$*" == "infra/document-analysis/train-classifier.py" ]] && [[ "${TEST_FAIL_TRAINING:-false}" != true ]]
MOCK
export TEST_REAL_GIT="$(command -v git)"
cat > "$test_dir/git" <<'MOCK'
#!/usr/bin/env bash
if [[ "${TEST_CLEAN_CHECKOUT:-false}" == true && "$*" == 'status --porcelain --untracked-files=all' ]]; then exit 0; fi
if [[ "${TEST_DIRTY_CHECKOUT:-false}" == true && "$*" == 'status --porcelain --untracked-files=all' ]]; then echo ' M changed'; exit 0; fi
exec "$TEST_REAL_GIT" "$@"
MOCK
# Set up or clean the isolated resources required by this test scenario.
chmod +x "$test_dir/az" "$test_dir/gh" "$test_dir/git" "$test_dir/curl" "$test_dir/sleep" "$test_dir/python3"
# Configure the test inputs or expected state for the scenario under test.
export PATH="$test_dir:$PATH" TEST_LOG="$test_dir/log" TEST_STATE="$test_dir"
if CUSTOMER_IDENTITY_TENANT_ID=tenant bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1; then
  echo "Partial customer identity settings were accepted." >&2
  exit 1
fi
grep -q 'Configure all four CUSTOMER_IDENTITY settings' "$test_dir/output"
if PROTOTYPE_DEMO_CUSTOMER_OBJECT_ID=invalid bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1; then
  echo "Invalid demo customer settings were accepted." >&2
  exit 1
fi
grep -q 'Demo customer seeding requires valid' "$test_dir/output"

# Reset the mocked Azure and Entra state before each independent quickstart case.
# Set up or exercise the behavior covered by this regression test.
reset_state() {
  # Set up or exercise the behavior covered by this regression test.
  : > "$TEST_LOG"
  : > "$TEST_STATE/mode"
  # Report the test result or a focused failure reason to the test runner.
  echo '[]' > "$TEST_STATE/roles"
  # Report the test result or a focused failure reason to the test runner.
  echo '{"id":"staff-object","web":{"redirectUris":["https://localhost:7241/signin-oidc"],"redirectUriSettings":[{"uri":"https://localhost:7241/signin-oidc","index":null}],"homePageUrl":"https://existing.example","implicitGrantSettings":{"enableIdTokenIssuance":true}}}' > "$TEST_STATE/staff"
}
# Manual setup deploys each layer in order, waits for bootstrap, and updates callbacks once.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Configure the test inputs or expected state for the scenario under test.
inputs=$'test-rg\nregistryname\nsql-server\nstorageaccount\napi-client\nstaff-client\nstaff-secret\naaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\nbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\nn\nyes\n'
# Both settings reach every deployment phase, and invalid settings fail before Azure calls.
reset_state
printf '%s' "$inputs" | DEPLOYMENT_MODE=warm TEST_EXPECT_CUSTOMER=true \
  CUSTOMER_IDENTITY_TENANT_ID=tenant CUSTOMER_IDENTITY_CLIENT_ID=customer-client \
  CUSTOMER_IDENTITY_INSTANCE=https://example.ciamlogin.com/ CUSTOMER_IDENTITY_CLIENT_SECRET=customer-test-secret \
  bash "$root/infra/quickstart-deploy.sh" > "$test_dir/output"
if grep -q 'customer-test-secret' "$TEST_LOG" "$test_dir/output"; then
  echo "Customer identity secret appeared in command logs." >&2
  exit 1
fi
[[ "$(cat "$test_dir/mode")" == warm ]]
reset_state
printf '%s' "$inputs" | TEST_EXPECT_DEMO_CUSTOMER=true \
  CUSTOMER_IDENTITY_TENANT_ID=aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa CUSTOMER_IDENTITY_CLIENT_ID=customer-client \
  CUSTOMER_IDENTITY_INSTANCE=https://example.ciamlogin.com/ CUSTOMER_IDENTITY_CLIENT_SECRET=customer-test-secret \
  PROTOTYPE_DEMO_CUSTOMER_OBJECT_ID=bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb \
  bash "$root/infra/quickstart-deploy.sh" > "$test_dir/output"
reset_state
if DEPLOYMENT_MODE=invalid bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1; then
  echo "Invalid deployment mode was accepted." >&2
  exit 1
fi
grep -q 'DEPLOYMENT_MODE must be cold or warm' "$test_dir/output"
[[ ! -s "$TEST_LOG" ]]
reset_state
printf '%s' "$inputs" | bash "$root/infra/quickstart-deploy.sh" > "$test_dir/output"
[[ "$(cat "$test_dir/mode")" == cold ]]
[[ "$(grep -c '^acr build ' "$TEST_LOG")" == 8 ]]
foundation_line="$(grep -n '^deployment group create --name mortgage-foundation ' "$TEST_LOG" | cut -d: -f1)"
first_build_line="$(grep -n '^acr build ' "$TEST_LOG" | head -n 1 | cut -d: -f1)"
last_build_line="$(grep -n '^acr build ' "$TEST_LOG" | tail -n 1 | cut -d: -f1)"
bootstrap_line="$(grep -n '^containerapp job start ' "$TEST_LOG" | cut -d: -f1)"
apps_line="$(grep -n '^deployment group create --name mortgage-apps ' "$TEST_LOG" | cut -d: -f1)"
[[ "$foundation_line" -lt "$first_build_line" && "$last_build_line" -lt "$bootstrap_line" && "$bootstrap_line" -lt "$apps_line" ]]
[[ "$(grep '^acr build ' "$TEST_LOG" | grep -c -- '--image [^ ]*:latest ')" == 8 ]]
for image in database-bootstrap products-api eligibility-api mortgages-api notifications-worker \
  outbox-publisher mortgages-web mortgages-staff-web; do
  [[ "$(grep -c -- "--image $image:latest " "$TEST_LOG")" == 1 ]]
done
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'deployment group create --name mortgage-foundation .*createSqlServer=true' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'deployment group create --name mortgage-bootstrap .*deployApps=false deployBootstrap=true createSqlServer=false' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'containerapp job start --name bootstrap-job' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'deployment group create --name mortgage-apps .*deployApps=true deployBootstrap=true createSqlServer=false' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q -- '--image mortgages-api:latest --file PD.Mortgages.Api/Dockerfile' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q -- '--image mortgages-web:latest --file PD.Mortgages.Customer.Web/Dockerfile' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q -- '--image notifications-worker:latest --file PD.Notifications.Worker/Dockerfile' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q -- '--image outbox-publisher:latest --file PD.Mortgages.OutboxPublisher/Dockerfile' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q -- '--image mortgages-staff-web:latest --file PD.Mortgages.Staff.Web/Dockerfile' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'curl .*https://customer.example/health/ready' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'curl .*https://staff.example/health/ready' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '.web.homePageUrl == "https://existing.example" and .web.implicitGrantSettings.enableIdTokenIssuance == true and (.web.redirectUris | length == 3)' "$TEST_STATE/staff" >/dev/null
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^gh ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "Manual GitHub mode called gh." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Creation's all-image policy ignores any inherited selective-build plan.
reset_state
APP_PLAN="$TEST_STATE/staff" BUILD_ALL=false BASE_SHA=1111111111111111111111111111111111111111 \
  AZURE_CONTAINER_REGISTRY=registryname bash infra/deployment/build-images.sh --all-latest > "$test_dir/output"
[[ "$(grep -c '^acr build ' "$TEST_LOG")" == 8 ]]

# A build failure must stop the common pipeline before bootstrap and app changes.
reset_state
if printf '%s' "$inputs" | TEST_FAIL_IMAGE_BUILD=true bash "$root/infra/quickstart-deploy.sh" > "$test_dir/output" 2>&1; then
  echo "Expected an image build failure to stop creation." >&2
  exit 1
fi
if grep -Eq '^containerapp job start |^deployment group create --name mortgage-(bootstrap|apps) ' "$TEST_LOG"; then
  echo "Creation continued after an image build failed." >&2
  exit 1
fi

# Redeployment passes existing TLS bindings through to the application templates.
reset_state
printf cold > "$TEST_STATE/mode"
printf '%s' "$inputs" | TEST_WEB_DOMAIN=true bash "$root/infra/quickstart-deploy.sh" > "$test_dir/output"
grep -q 'containerapp show --resource-group test-rg --name ca-pd-mortgage-staff-web' "$TEST_LOG"

# A private setup file avoids prompts but must match the currently selected subscription and tenant.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -n '{
  confirmed:true,
  subscriptionId:"subscription-id",
  tenantId:"tenant-id",
  resourceGroup:"test-rg",
  location:"uksouth",
  registry:"registryname",
  sqlServer:"sql-server",
  storageAccount:"storageaccount",
  mortgageApiClientId:"api-client",
  staffClientId:"staff-client",
  staffClientSecret:"staff-secret",
  productsApiKey:"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  eligibilityApiKey:"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
  configureGitHub:true,
  githubRepository:"owner/repo"
}' > "$test_dir/setup.json"
# Configure the test inputs or expected state for the scenario under test.
PROTOTYPE_SETUP_CONFIG="$test_dir/setup.json" \
  bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
if grep -Eq 'Resource group name|Mortgage API application|Staff web application|Configure the existing GitHub deployment identity|GitHub repository \(owner/name\)' "$test_dir/output"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "The structured setup quickstart prompted for configured values." >&2
  # Set up or exercise the behavior covered by this regression test.
  exit 1
fi
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'gh variable set AZURE_RESOURCE_GROUP --repo owner/repo --body test-rg' "$TEST_LOG"

# Existing SQL servers are reused rather than redeployed.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq '.subscriptionId = "wrong-subscription"' "$test_dir/setup.json" > "$test_dir/setup.json.new"
# Set up or clean the isolated resources required by this test scenario.
mv "$test_dir/setup.json.new" "$test_dir/setup.json"
# Check the expected outcome or safety condition for this regression scenario.
if PROTOTYPE_SETUP_CONFIG="$test_dir/setup.json" \
  bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected a setup configuration for another subscription to be rejected." >&2
  # Set up or exercise the behavior covered by this regression test.
  exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q 'deployment group create' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Deployed resources despite a setup subscription mismatch." >&2
  # Set up or exercise the behavior covered by this regression test.
  exit 1
fi

# A failed database bootstrap must stop before any app deployment.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Prepare the fixture or captured output used by the following regression checks.
printf '%s' "$inputs" | TEST_EXISTING_SERVER=true bash "$root/infra/quickstart-deploy.sh" > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'deployment group create --name mortgage-foundation .*createSqlServer=false' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'deployment group create --name mortgage-bootstrap .*createSqlServer=false' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'deployment group create --name mortgage-apps .*createSqlServer=false' "$TEST_LOG"

# New groups receive only the documented Contributor and constrained queue-admin grants.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Check the expected outcome or safety condition for this regression scenario.
if printf '%s' "$inputs" | TEST_JOB_STATUS=Failed bash "$root/infra/quickstart-deploy.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected a failed bootstrap to fail the quickstart." >&2
  # Set up or exercise the behavior covered by this regression test.
  exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q 'deployment group create --name mortgage-apps' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "The quickstart deployed apps after the bootstrap failed." >&2
  # Set up or exercise the behavior covered by this regression test.
  exit 1
fi

# Existing grants and callbacks are not rewritten on a rerun.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Configure the test inputs or expected state for the scenario under test.
new_inputs=$'test-rg\nuksouth\nregistryname\nsql-server\nstorageaccount\napi-client\nstaff-client\nstaff-secret\naaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\nbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\ny\nowner/repo\nyes\n'
# Prepare the fixture or captured output used by the following regression checks.
printf '%s' "$new_inputs" | TEST_GROUP_EXISTS=false bash "$root/infra/quickstart-deploy.sh" > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'group create --name test-rg --location uksouth' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'role assignment create .*--role Contributor --scope /subscriptions/subscription-id/resourceGroups/test-rg ' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'role assignment create .*--role f58310d9-a9f6-439a-9e8d-f62e7b41a168 .*--condition-version 2.0' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e 'any(.[]; .roleDefinitionName == "Role Based Access Control Administrator" and
  (.scope | endswith("/queues/queue-submission-notifications")) and
  (.condition | contains("@Request[Microsoft.Authorization/roleAssignments:PrincipalId]") and
    contains("@Resource[Microsoft.Authorization/roleAssignments:PrincipalId]") and
    contains("22222222-3333-4444-5555-666666666666") and
    contains("33333333-4444-5555-6666-777777777777") and
    contains("69a216fc-b8fb-44d8-bc22-1f3c2cd27a39") and
    contains("4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0")))' "$TEST_STATE/roles" >/dev/null
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'gh variable set AZURE_RESOURCE_GROUP --repo owner/repo --body test-rg' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'gh variable set AZURE_CONTAINER_REGISTRY --repo owner/repo --body registryname' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'gh variable set AZURE_SUBSCRIPTION_ID --repo owner/repo --body subscription-id' "$TEST_LOG"

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
existing_auto_inputs=$'test-rg\nregistryname\nsql-server\nstorageaccount\napi-client\nstaff-client\nstaff-secret\naaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\nbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\ny\nowner/repo\nyes\n'
# Prepare the fixture or captured output used by the following regression checks.
printf '%s' "$existing_auto_inputs" | TEST_EXISTING_SERVER=true bash "$root/infra/quickstart-deploy.sh" > "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
if grep -Eq '^role assignment create|^rest --method patch|^group create' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Rerun repeated an existing assignment or redirect update." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Cancellation and every setup failure must avoid reporting or applying later changes.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Configure the test inputs or expected state for the scenario under test.
cancel_inputs="${new_inputs%yes$'\n'}no"$'\n'
# Check the expected outcome or safety condition for this regression scenario.
if printf '%s' "$cancel_inputs" | TEST_GROUP_EXISTS=false bash "$root/infra/quickstart-deploy.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected cancellation to fail." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -Eq '^group create|^role assignment create|^rest --method (patch|post)|^gh variable set|^deployment group create' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Cancellation made changes." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Set up or exercise the behavior covered by this regression test.
for failure in TEST_FAIL_ROLE TEST_FAIL_PATCH TEST_SKIP_PATCH TEST_FAIL_GH; do
  # Tenant mismatches and legacy notification layouts block deployment before ARM changes.
  # Set up or exercise the behavior covered by this regression test.
  reset_state
  # Check the expected outcome or safety condition for this regression scenario.
  if printf '%s' "$existing_auto_inputs" | env "$failure=true" bash "$root/infra/quickstart-deploy.sh" > "$test_dir/output" 2>&1; then
    # Report the test result or a focused failure reason to the test runner.
    echo "Expected $failure to fail the quickstart." >&2;
      # Fail this scenario immediately when its expected safety property is violated.
      exit 1
  fi
  # Check the expected outcome or safety condition for this regression scenario.
  if grep -q 'GitHub repository variables updated' "$test_dir/output"; then
    # Report the test result or a focused failure reason to the test runner.
    echo "Reported GitHub success after $failure." >&2;
      # Fail this scenario immediately when its expected safety property is violated.
      exit 1
  fi
  # Check the expected outcome or safety condition for this regression scenario.
  if [[ "$failure" != TEST_FAIL_GH ]] && grep -q '^gh variable set ' "$TEST_LOG"; then
    # Report the test result or a focused failure reason to the test runner.
    echo "Changed GitHub variables after $failure." >&2;
      # Fail this scenario immediately when its expected safety property is violated.
      exit 1
  fi
done

# Never overwrite a queue-scoped RBAC condition that differs from the expected condition.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Check the expected outcome or safety condition for this regression scenario.
if printf '%s' "$existing_auto_inputs" | TEST_GITHUB_TENANT=other bash "$root/infra/quickstart-deploy.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected tenant mismatch to fail." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q 'deployment group create' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "Tenant mismatch deployed resources." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Indexed Entra redirect settings are rejected before deployment or Graph writes.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Check the expected outcome or safety condition for this regression scenario.
if printf '%s' "$inputs" | TEST_LEGACY_APP=true bash "$root/infra/quickstart-deploy.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected legacy consumer to block deployment." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'older notification publisher' "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^deployment group create' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Changed infrastructure while a legacy consumer was present." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Unattended mode reuses existing app-role grants and makes no interactive GitHub or group changes.
# Set up or exercise the behavior covered by this regression test.
reset_state
# Report the test result or a focused failure reason to the test runner.
echo '[{"scope":"/subscriptions/subscription-id/resourceGroups/test-rg/providers/Microsoft.ServiceBus/namespaces/test-sb/queues/queue-submission-notifications","roleDefinitionName":"Role Based Access Control Administrator","roleDefinitionId":"/roles/f58310d9-a9f6-439a-9e8d-f62e7b41a168","condition":"different","conditionVersion":"2.0"}]' > "$TEST_STATE/roles"
# Check the expected outcome or safety condition for this regression scenario.
if printf '%s' "$existing_auto_inputs" | bash "$root/infra/quickstart-deploy.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected a conflicting RBAC condition to fail." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'existing queue-scoped RBAC administrator assignment has a different condition' "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q 'role assignment create .*--role f58310d9' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Conflicting assignment was overwritten." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Set up or exercise the behavior covered by this regression test.
reset_state
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq '.web.redirectUriSettings[0].index = 1' "$TEST_STATE/staff" > "$TEST_STATE/staff.new"
# Set up or clean the isolated resources required by this test scenario.
mv "$TEST_STATE/staff.new" "$TEST_STATE/staff"
# Check the expected outcome or safety condition for this regression scenario.
if printf '%s' "$inputs" | bash "$root/infra/quickstart-deploy.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected indexed redirect settings to block deployment." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -Eq '^deployment group create|^rest --method patch' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Changed resources despite indexed redirect settings." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Set up or exercise the behavior covered by this regression test.
reset_state
# Configure the test inputs or expected state for the scenario under test.
export AUTOMATED_DEPLOYMENT=true AZURE_CLIENT_ID=github-client AZURE_SUBSCRIPTION_ID=subscription-id \
  AZURE_RESOURCE_GROUP=test-rg AZURE_CONTAINER_REGISTRY=registryname AZURE_SQL_SERVER=sql-server \
  AZURE_STORAGE_ACCOUNT=storageaccount MORTGAGE_API_CLIENT_ID=api-client STAFF_CLIENT_ID=staff-client \
  STAFF_CLIENT_SECRET=staff-secret PRODUCTS_API_KEY=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa \
  ELIGIBILITY_API_KEY=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb TEST_EXPECTED_PRINCIPAL=github-principal \
  TEST_EXPECTED_TYPE=ServicePrincipal
if OPERATOR_HEALTH_KEY=invalid TEST_AUTOMATED_ASSIGNMENT=true \
  bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1; then
  echo "Invalid operator key was accepted." >&2
  exit 1
fi
if grep -q '^deployment group create' "$TEST_LOG"; then
  echo "Deployment started despite an invalid operator key." >&2
  exit 1
fi
reset_state
# Configure the test inputs or expected state for the scenario under test.
TEST_AUTOMATED_ASSIGNMENT=true bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'deployment group create --name mortgage-apps' "$TEST_LOG"
grep -q '^python3 infra/document-analysis/train-classifier.py$' "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if grep -Eq '^gh |^rest --method post|^group create' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Unattended deployment changed GitHub, group, or app-role configuration." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

reset_state
CREATE_IMMUTABLE_IMAGES=true TEST_CLEAN_CHECKOUT=true TEST_AUTOMATED_ASSIGNMENT=true \
  GITHUB_SHA="$(git rev-parse HEAD)" RELEASE_MANIFEST="$test_dir/manifest.json" \
  BOOTSTRAP_EXECUTION_FILE="$test_dir/execution" \
  bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output"
[[ "$(grep -c '^acr build ' "$TEST_LOG")" == 8 ]]
jq -e '.images | length == 8' "$test_dir/manifest.json" >/dev/null
[[ "$(cat "$test_dir/execution")" == job-execution ]]
rm -f -- "$test_dir/manifest.json" "$test_dir/execution"
reset_state
if CREATE_IMMUTABLE_IMAGES=true TEST_DIRTY_CHECKOUT=true TEST_AUTOMATED_ASSIGNMENT=true \
  GITHUB_SHA="$(git rev-parse HEAD)" RELEASE_MANIFEST="$test_dir/manifest.json" \
  BOOTSTRAP_EXECUTION_FILE="$test_dir/execution" \
  bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1; then
  echo "Immutable creation accepted a dirty checkout." >&2
  exit 1
fi
if grep -q '^deployment group create' "$TEST_LOG"; then
  echo "A dirty checkout started deployment." >&2
  exit 1
fi
reset_state
if CREATE_IMMUTABLE_IMAGES=true TEST_CLEAN_CHECKOUT=true TEST_AUTOMATED_ASSIGNMENT=true \
  TEST_IMAGE_DIGEST=invalid GITHUB_SHA="$(git rev-parse HEAD)" RELEASE_MANIFEST="$test_dir/manifest.json" \
  BOOTSTRAP_EXECUTION_FILE="$test_dir/execution" \
  bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1; then
  echo "Immutable creation accepted an invalid image digest." >&2
  exit 1
fi
if grep -Eq '^deployment group create --name mortgage-(bootstrap|apps)' "$TEST_LOG"; then
  echo "Bootstrap or applications were deployed with an invalid image digest." >&2
  exit 1
fi

# Training failure must stop deployment before applications are changed.
reset_state
if TEST_FAIL_TRAINING=true TEST_AUTOMATED_ASSIGNMENT=true \
  bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1; then
  echo "Deployment continued after classifier training failed." >&2
  exit 1
fi
if grep -q 'deployment group create --name mortgage-apps' "$TEST_LOG"; then
  echo "Applications were deployed after classifier training failed." >&2
  exit 1
fi

# Missing retained identities or app roles are hard preflight failures.
# Set up or exercise the behavior covered by this regression test.
for failure in TEST_MISSING_IDENTITY TEST_AUTOMATED_ASSIGNMENT; do
  # A legacy scheduled publisher is never silently replaced by the continuous worker.
  # Set up or exercise the behavior covered by this regression test.
  reset_state
  # Check the expected outcome or safety condition for this regression scenario.
  if [[ "$failure" == TEST_MISSING_IDENTITY ]]; then
    # Check the expected outcome or safety condition for this regression scenario.
    if TEST_MISSING_IDENTITY=true bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1; then
      # Report the test result or a focused failure reason to the test runner.
      echo "Expected missing identity to fail." >&2;
        # Fail this scenario immediately when its expected safety property is violated.
        exit 1
    fi
  # Set up or exercise the behavior covered by this regression test.
  else
    # Check the expected outcome or safety condition for this regression scenario.
    if TEST_AUTOMATED_ASSIGNMENT=false bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1; then
      # Report the test result or a focused failure reason to the test runner.
      echo "Expected missing app role to fail." >&2;
        # Fail this scenario immediately when its expected safety property is violated.
        exit 1
    fi
  fi
  # Check the expected outcome or safety condition for this regression scenario.
  if grep -q '^deployment group create' "$TEST_LOG"; then
    # Report the test result or a focused failure reason to the test runner.
    echo "Deployed resources despite missing prerequisites." >&2;
      # Fail this scenario immediately when its expected safety property is violated.
      exit 1
  fi
done

# Set up or exercise the behavior covered by this regression test.
reset_state
# Check the expected outcome or safety condition for this regression scenario.
if printf '%s' "$existing_auto_inputs" | TEST_AUTOMATED_ASSIGNMENT=true TEST_LEGACY_PUBLISHER_JOB=true \
  bash "$root/infra/quickstart-deploy.sh" > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected a legacy scheduled publisher to block quickstart." >&2
  # Set up or exercise the behavior covered by this regression test.
  exit 1
fi
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'legacy scheduled publisher job exists' "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^deployment group create' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Quickstart changed infrastructure while the legacy publisher job was present." >&2
  # Set up or exercise the behavior covered by this regression test.
  exit 1
fi

reset_state
TEST_AUTOMATED_ASSIGNMENT=true TEST_DEPLOY_FAILURE_NAME=mortgage-bootstrap TEST_DEPLOY_FAILURE_COUNT=2 \
  bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1
[[ "$(grep -c '^deployment group create --name mortgage-bootstrap ' "$TEST_LOG")" == 3 ]]
[[ "$(grep -c '^deployment group create --name mortgage-apps ' "$TEST_LOG")" == 1 ]]
grep -q 'Bicep warning: test warning' "$test_dir/output"
grep -q 'ConflictingDatabaseOperation' "$test_dir/output"
grep -q 'retrying mortgage-bootstrap in 120 seconds' "$test_dir/output"

reset_state
TEST_AUTOMATED_ASSIGNMENT=true TEST_EXISTING_SERVER=true TEST_DEPLOY_FAILURE_NAME=mortgage-foundation \
  bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1
[[ "$(grep -c '^deployment group create --name mortgage-foundation ' "$TEST_LOG")" == 2 ]]

reset_state
TEST_AUTOMATED_ASSIGNMENT=true TEST_DEPLOY_FAILURE_NAME=mortgage-apps \
  bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1
[[ "$(grep -c '^deployment group create --name mortgage-apps ' "$TEST_LOG")" == 2 ]]

reset_state
TEST_AUTOMATED_ASSIGNMENT=true TEST_DEPLOY_FAILURE_NAME=mortgage-bootstrap TEST_DEPLOY_FAILURE_KIND=ai \
  TEST_DEPLOY_FAILURE_COUNT=2 AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT=retained-ai \
  bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1
[[ "$(grep -c '^deployment group create --name mortgage-bootstrap ' "$TEST_LOG")" == 3 ]]
[[ "$(grep -c '^deployment group create --name mortgage-apps ' "$TEST_LOG")" == 1 ]]
grep -q 'InternalServerError' "$test_dir/output"
grep -q 'Document Intelligence returned an internal error while updating; retrying mortgage-bootstrap in 120 seconds' "$test_dir/output"

for kind in mixed other nested-other invalid multiple ai-foreign ai-mixed ai-sibling ai-create; do
  reset_state
  status=0
  TEST_AUTOMATED_ASSIGNMENT=true TEST_DEPLOY_FAILURE_NAME=mortgage-bootstrap TEST_DEPLOY_FAILURE_KIND="$kind" \
    bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1 || status=$?
  if [[ "$status" != 43 ]]; then
    echo "Expected $kind deployment error to return its original status, got $status." >&2
    exit 1
  fi
  [[ "$(grep -c '^deployment group create --name mortgage-bootstrap ' "$TEST_LOG")" == 1 ]]
  if grep -q '^deployment group create --name mortgage-apps ' "$TEST_LOG"; then
    echo "Apps deployed after $kind deployment error." >&2
    exit 1
  fi
done

reset_state
if TEST_AUTOMATED_ASSIGNMENT=true TEST_DEPLOY_FAILURE_NAME=mortgage-bootstrap TEST_DEPLOY_FAILURE_COUNT=10 \
  bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1; then
  echo "Expected persistent SQL conflict to fail." >&2
  exit 1
fi
[[ "$(grep -c '^deployment group create --name mortgage-bootstrap ' "$TEST_LOG")" == 4 ]]
grep -q 'retrying mortgage-bootstrap in 180 seconds' "$test_dir/output"
grep -q 'ConflictingDatabaseOperation' "$test_dir/output"
if grep -q '^deployment group create --name mortgage-apps ' "$TEST_LOG"; then
  echo "Apps deployed after SQL retry exhaustion." >&2
  exit 1
fi

reset_state
status=0
TEST_AUTOMATED_ASSIGNMENT=true TEST_DEPLOY_FAILURE_NAME=mortgage-bootstrap TEST_DEPLOY_FAILURE_KIND=ai \
  TEST_DEPLOY_FAILURE_COUNT=10 bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1 || status=$?
[[ "$status" == 43 ]]
[[ "$(grep -c '^deployment group create --name mortgage-bootstrap ' "$TEST_LOG")" == 4 ]]
if grep -q '^deployment group create --name mortgage-apps ' "$TEST_LOG"; then
  echo "Apps deployed after Document Intelligence retry exhaustion." >&2; exit 1
fi

reset_state
status=0
TEST_AUTOMATED_ASSIGNMENT=true TEST_DEPLOY_FAILURE_NAME=mortgage-foundation TEST_DEPLOY_FAILURE_KIND=ai \
  bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1 || status=$?
[[ "$status" == 43 ]]
[[ "$(grep -c '^deployment group create --name mortgage-foundation ' "$TEST_LOG")" == 1 ]]

reset_state
if TEST_AUTOMATED_ASSIGNMENT=true TEST_DEPLOY_FAILURE_NAME=mortgage-foundation \
  bash "$root/infra/quickstart-deploy.sh" </dev/null > "$test_dir/output" 2>&1; then
  echo "Expected SQL server creation conflict to fail without retry." >&2
  exit 1
fi
[[ "$(grep -c '^deployment group create --name mortgage-foundation ' "$TEST_LOG")" == 1 ]]

# Report the test result or a focused failure reason to the test runner.
echo "Quickstart mock tests passed."
