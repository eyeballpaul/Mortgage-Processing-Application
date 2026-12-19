#!/usr/bin/env bash
# Set up or exercise the behavior covered by this regression test.
set -euo pipefail
# Mock CI, Git, ACR and Container Apps to verify build, plan, release and infra-preview gates.
# Set up or exercise the behavior covered by this regression test.
cd "$(dirname "$0")/../.."
# Configure the test inputs or expected state for the scenario under test.
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-release-test.XXXXXXXX")"
# Set up or clean the isolated resources required by this test scenario.
trap 'rm -f -- "$test_dir/az" "$test_dir/gh" "$test_dir/git" "$test_dir/curl" "$test_dir/sleep" "$test_dir/log" "$test_dir/output" "$test_dir/manifest.json" "$test_dir/manifest-backup.json" "$test_dir/manifest-new.json" "$test_dir/app-plan.json" "$test_dir/infra-preview.json"; rmdir "$test_dir"' EXIT

# Prepare the fixture or captured output used by the following regression checks.
cat > "$test_dir/az" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$TEST_LOG"
source infra/deployment/services.sh
case "$*" in
  "account show "*) echo sub ;;
  "group exists "*) echo "${TEST_GROUP_EXISTS:-true}" ;;
  "resource list "*) if [[ -n "${TEST_REGISTRIES:-}" ]]; then echo "$TEST_REGISTRIES"; else echo '[{"name":"test"}]'; fi ;;
  "acr build "*) : ;;
  "acr repository show "*)
    if [[ "$*" == *"--query digest"* ]]; then echo "$TEST_DIGEST"; fi ;;
  "acr show "*) echo test.azurecr.io ;;
  "containerapp list "*)
    for service in "${app_services[@]}"; do
      if [[ "$service" != "${TEST_MISSING_SERVICE:-}" ]]; then service_app_name "$service"; fi
    done | jq -Rsc 'split("\n") | map(select(length > 0) | {name:.})' ;;
  "containerapp show "*)
    if [[ "$*" == *"--query properties.configuration.ingress.fqdn"* ]]; then
      echo app.example
    else
      name="$4"
      case "$name" in
        ca-pd-mortgage-products-api) logical=products-api; repository=products-api ;;
        ca-pd-mortgage-eligibility-api) logical=eligibility-api; repository=eligibility-api ;;
        ca-pd-mortgage-api) logical=mortgage-api; repository=mortgages-api ;;
        ca-pd-mortgage-staff-web) logical=staff-web; repository=mortgages-staff-web ;;
        ca-pd-mortgage-customer-web) logical=mortgages-web; repository=mortgages-web ;;
        ca-pd-mortgage-notifications) logical=notifications-worker; repository=notifications-worker ;;
        ca-pd-mortgage-outbox-publisher) logical=outbox-publisher; repository=outbox-publisher ;;
        *) echo "Unexpected app $name" >&2; exit 1 ;;
      esac
      baseline="${TEST_BASELINE_ALL:-}"
      if [[ "${TEST_BEHIND_SERVICE:-}" == "$logical" ]]; then baseline="$TEST_BEHIND_COMMIT"; fi
      if [[ "${TEST_UNVERIFIED_SERVICE:-}" == "$logical" ]]; then baseline=""; fi
      digest="${TEST_BASELINE_DIGEST:-}"
      image="test.azurecr.io/$repository@$TEST_DIGEST"
      if [[ "${TEST_DRIFT_SERVICE:-}" == "$logical" ]]; then image="test.azurecr.io/$repository:drift"; fi
      jq -n --arg name "$name" --arg image "$image" --arg baseline "$baseline" --arg digest "$digest" \
        --arg worker "${TEST_WORKER_MODEL:-separate}" \
        '{id:("/app/" + $name),tags:{"pd-deployed-commit":$baseline,"pd-deployed-digest":$digest},
          identity:{userAssignedIdentities:{"/identity":{}}},properties:{configuration:{activeRevisionsMode:"Single"},template:{containers:[{image:$image,env:[{name:"AZURE_CLIENT_ID",value:"client"},{name:"Notifications__WorkerModel",value:$worker}]}]}}}'
    fi ;;
  "containerapp revision list "*)
    name="$5"
    case "$name" in
      ca-pd-mortgage-products-api) logical=products-api; repository=products-api ;;
      ca-pd-mortgage-eligibility-api) logical=eligibility-api; repository=eligibility-api ;;
      ca-pd-mortgage-api) logical=mortgage-api; repository=mortgages-api ;;
      ca-pd-mortgage-staff-web) logical=staff-web; repository=mortgages-staff-web ;;
      ca-pd-mortgage-customer-web) logical=mortgages-web; repository=mortgages-web ;;
      ca-pd-mortgage-notifications) logical=notifications-worker; repository=notifications-worker ;;
      ca-pd-mortgage-outbox-publisher) logical=outbox-publisher; repository=outbox-publisher ;;
      *) echo "Unexpected app $name" >&2; exit 1 ;;
    esac
    image="test.azurecr.io/$repository@$TEST_DIGEST"
    if [[ "${TEST_REVISION_DRIFT_SERVICE:-}" == "$logical" ]]; then image="test.azurecr.io/$repository:drift"; fi
    jq -n --arg name "$name" --arg image "$image" '[{name:($name + "--revision"),properties:{active:true,template:{containers:[{image:$image}]}}}]' ;;
  "identity show "*) echo '{"id":"/identity","clientId":"client"}' ;;
  "containerapp job list "*)
    if [[ "${TEST_JOB_MISSING:-false}" == true ]]; then echo '[]'
    else echo '[{"name":"job-pd-mortgage-db-bootstrap"}]'; fi ;;
  "containerapp job show "*)
    if [[ "$*" == *"job-pd-mortgage-outbox-recovery"* ]]; then
      jq -n --arg image "${TEST_RECOVERY_IMAGE:-test.azurecr.io/outbox-publisher@$TEST_DIGEST}" \
        --arg schedule "${TEST_RECOVERY_SCHEDULE:-0 * * * *}" \
        '{id:"/subscriptions/sub/resourceGroups/rg/providers/Microsoft.App/jobs/job-pd-mortgage-outbox-recovery",
          tags:{application:"pd-mortgages-demo",managedBy:"bicep"},
          properties:{configuration:{triggerType:"Schedule",scheduleTriggerConfig:{cronExpression:$schedule}},
            template:{containers:[{image:$image}]}}}'
    elif [[ "$*" == *"--query id"* ]]; then
      echo /job
    else
      jq -n --arg image "${TEST_JOB_IMAGE:-test.azurecr.io/database-bootstrap:latest}" \
        --arg commit "${TEST_JOB_COMMIT:-}" --arg digest "${TEST_JOB_DIGEST:-}" \
        --arg job_arg "${TEST_JOB_ARG:-original}" \
        '{id:"/job",tags:{"pd-bootstrap-commit":$commit,"pd-bootstrap-digest":$digest},
          properties:{template:{containers:[{image:$image,args:[$job_arg]}]}}}'
    fi ;;
  "containerapp job start "*) echo execution ;;
  "containerapp job execution show "*) echo "${TEST_JOB_STATUS:-Succeeded}" ;;
  "containerapp update "*)
    if [[ -n "${TEST_FAIL_SERVICE:-}" && "$(service_app_name "$TEST_FAIL_SERVICE")" == "$4" ]]; then echo "Update failed" >&2; exit 1; fi ;;
  "containerapp job update "*|"tag update "*) : ;;
  "bicep build "*) echo '{"resources":[]}' ;;
  "deployment group what-if "*) jq -n --arg change "${TEST_CHANGE:-Create}" \
    --argjson diagnostics "${TEST_DIAGNOSTICS:-[]}" \
    '{changes:[{resourceId:"/new",changeType:$change}],diagnostics:$diagnostics}' ;;
  "deployment group create "*) : ;;
  *) echo "Unexpected az invocation: $*" >&2; exit 1 ;;
esac
MOCK
# Prepare the fixture or captured output used by the following regression checks.
cat > "$test_dir/gh" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
case "$1" in
  api)
    if [[ "$2" == */git/ref/heads/main ]]; then echo "${TEST_MAIN_SHA:-$GITHUB_SHA}"; exit 0; fi
    jq -n --arg path "${TEST_WORKFLOW:-.github/workflows/ci.yml}" --arg sha "${TEST_RUN_SHA:-$GITHUB_SHA}" \
      --arg conclusion "${TEST_CONCLUSION:-success}" \
      '{path:$path,head_branch:"main",event:"workflow_dispatch",head_sha:$sha,status:"completed",conclusion:$conclusion,run_attempt:1}' ;;
  run)
    if [[ "$*" == *"infra-preview-1"* ]]; then
      cp "$TEST_DIR/infra-preview.json" "${@: -1}/infra-preview.json"
    elif [[ "$*" == *"app-plan-1"* ]]; then
      cp "$TEST_DIR/app-plan.json" "${@: -1}/app-plan.json"
    else
      cp "$TEST_DIR/manifest.json" "${@: -1}/release-manifest.json"
    fi ;;
  *) exit 1 ;;
esac
MOCK
# Prepare the fixture or captured output used by the following regression checks.
cat > "$test_dir/git" <<'MOCK'
#!/usr/bin/env bash
if [[ -n "${TEST_BEHIND_COMMIT:-}" && "$*" == *"$TEST_BEHIND_COMMIT"* ]]; then
  case "$1" in
    merge-base) exit 0 ;;
    diff) printf 'PD.Products.Api/Program.cs\0'; exit 0 ;;
  esac
fi
exec "$TEST_REAL_GIT" "$@"
MOCK
# Prepare the fixture or captured output used by the following regression checks.
cat > "$test_dir/curl" <<'MOCK'
#!/usr/bin/env bash
exit "${TEST_CURL_EXIT:-0}"
MOCK
# Prepare the fixture or captured output used by the following regression checks.
cat > "$test_dir/sleep" <<'MOCK'
#!/usr/bin/env bash
exit 0
MOCK
# Configure the test inputs or expected state for the scenario under test.
export TEST_REAL_GIT
# Configure the test inputs or expected state for the scenario under test.
TEST_REAL_GIT="$(command -v git)"
# Set up or clean the isolated resources required by this test scenario.
chmod +x "$test_dir/az" "$test_dir/gh" "$test_dir/git" "$test_dir/curl" "$test_dir/sleep"
# Configure the test inputs or expected state for the scenario under test.
export PATH="$test_dir:$PATH" TEST_DIR="$test_dir" TEST_LOG="$test_dir/log"
# Configure the test inputs or expected state for the scenario under test.
export AZURE_SUBSCRIPTION_ID=sub AZURE_RESOURCE_GROUP=rg AZURE_CONTAINER_REGISTRY=test
# Configure the test inputs or expected state for the scenario under test.
export GITHUB_REPOSITORY=owner/repo GITHUB_SHA RELEASE_RUN_ID=123
# Configure the test inputs or expected state for the scenario under test.
GITHUB_SHA="$(git rev-parse HEAD)"
# Configure the test inputs or expected state for the scenario under test.
export TEST_DIGEST="sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
# Configure the test inputs or expected state for the scenario under test.
export RELEASE_MANIFEST="$test_dir/manifest.json"

# Image builds require an existing prototype group and registry; unchanged commits build nothing.
# Configure the test inputs or expected state for the scenario under test.
TEST_GROUP_EXISTS=false BUILD_ALL=true bash infra/deployment/build-images.sh > "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
[[ ! -e "$RELEASE_MANIFEST" ]]
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^acr build' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "Built an image without a resource group." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# A release updates only its selected app and requires a successful matching CI artifact.
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
TEST_REGISTRIES='[]' BUILD_ALL=true bash infra/deployment/build-images.sh > "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
[[ ! -e "$RELEASE_MANIFEST" ]]
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^acr build' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "Built an image without a registry." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
BASE_SHA="$GITHUB_SHA" bash infra/deployment/build-images.sh > "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
[[ "$(jq '.images | length' "$RELEASE_MANIFEST")" == 0 ]]
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^acr build' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "Built unchanged images." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
BUILD_ALL=true bash infra/deployment/build-images.sh > "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
[[ "$(grep -c '^acr build ' "$TEST_LOG")" == 8 ]]
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e --arg sha "$GITHUB_SHA" '.commit == $sha and (.images | length == 8)' "$RELEASE_MANIFEST" >/dev/null

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
RELEASE_SERVICE=products-api bash infra/deployment/release-service.sh > "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
[[ "$(grep -c '^containerapp update ' "$TEST_LOG")" == 1 ]]
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q "^containerapp update --name ca-pd-mortgage-products-api .*products-api@$TEST_DIGEST" "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^containerapp job \|^deployment group ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "Release modified another target." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

cp "$RELEASE_MANIFEST" "$test_dir/manifest-backup.json"
printf '%s\n' '{"targets":[{"service":"products-api","status":"unchanged"}],"bootstrapBuild":false}' > "$test_dir/app-plan.json"
: > "$TEST_LOG"
APP_PLAN="$test_dir/app-plan.json" BASE_SHA="$GITHUB_SHA" BUILD_TARGET=products-api \
  bash infra/deployment/build-images.sh > "$test_dir/output"
[[ "$(grep -c '^acr build ' "$TEST_LOG")" == 1 ]]
grep -q -- '--image products-api:' "$TEST_LOG"
jq -e '.images | keys == ["products-api"]' "$RELEASE_MANIFEST" >/dev/null
: > "$TEST_LOG"
RELEASE_SERVICE=products-api bash infra/deployment/release-service.sh > "$test_dir/output"
[[ "$(grep -c '^containerapp update ' "$TEST_LOG")" == 1 ]]
: > "$TEST_LOG"
if BUILD_TARGET=invalid bash infra/deployment/build-images.sh > "$test_dir/output" 2>&1; then
  echo "An invalid target was accepted." >&2
  exit 1
fi
if grep -q '^acr build ' "$TEST_LOG"; then
  echo "An invalid target built an image." >&2
  exit 1
fi
cp "$test_dir/manifest-backup.json" "$RELEASE_MANIFEST"

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_CONCLUSION=failure RELEASE_SERVICE=products-api bash infra/deployment/release-service.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "An unsuccessful CI run was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^containerapp update ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "An unverified run updated an app." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_WORKER_MODEL=legacy RELEASE_SERVICE=mortgage-api bash infra/deployment/release-service.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A legacy mortgage consumer was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^containerapp update ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "Legacy app was updated." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_RUN_SHA=0000000000000000000000000000000000000000 RELEASE_SERVICE=products-api \
  bash infra/deployment/release-service.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A manifest from another commit was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_CURL_EXIT=22 RELEASE_SERVICE=mortgages-web bash infra/deployment/release-service.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "An unready public app was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^tag update' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "Unready app received a success tag." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_JOB_STATUS=Failed RELEASE_SERVICE=database-bootstrap bash infra/deployment/release-service.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A failed bootstrap was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^tag update\|^containerapp update ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "Failed migration changed an app or success tag." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

: > "$TEST_LOG"
if TEST_JOB_STATUS=Running RELEASE_SERVICE=database-bootstrap bash infra/deployment/release-service.sh > "$test_dir/output" 2>&1; then
  echo "A timed-out bootstrap was accepted." >&2
  exit 1
fi
grep -q 'timed out; inspect Azure before retrying' "$test_dir/output"
if grep -q '^tag update\|^containerapp update ' "$TEST_LOG"; then
  echo "A timed-out migration changed an app or success tag." >&2
  exit 1
fi

# Planning compares live app revisions against a verified baseline and builds changed services only.
# Configure the test inputs or expected state for the scenario under test.
export APP_PLAN="$test_dir/app-plan.json" TEST_BASELINE_ALL="$GITHUB_SHA" TEST_BASELINE_DIGEST="$TEST_DIGEST"
# Configure the test inputs or expected state for the scenario under test.
export TEST_BEHIND_SERVICE=products-api TEST_BEHIND_COMMIT=1111111111111111111111111111111111111111
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
TEST_BASELINE_ALL= TEST_BASELINE_DIGEST= TEST_BEHIND_SERVICE= bash infra/deployment/plan-apps.sh > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '[.targets[] | select(.status == "deploy")] | length == 7' "$APP_PLAN" >/dev/null

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
TEST_REVISION_DRIFT_SERVICE=staff-web bash infra/deployment/plan-apps.sh > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '.targets[] | select(.service == "staff-web" and .status == "deploy")' "$APP_PLAN" >/dev/null

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Run the target shell workflow against the isolated test fixtures.
bash infra/deployment/plan-apps.sh > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '[.targets[] | select(.status == "deploy") | .service] == ["products-api"]' "$APP_PLAN" >/dev/null
# Configure the test inputs or expected state for the scenario under test.
BASE_SHA="$GITHUB_SHA" bash infra/deployment/build-images.sh > "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
[[ "$(grep -c '^acr build ' "$TEST_LOG")" == 2 ]]
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q -- '--image products-api:' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q -- '--image database-bootstrap:' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e --slurpfile manifest "$RELEASE_MANIFEST" '
  .commit == $manifest[0].commit and .registry == $manifest[0].registry and
  all(.targets[] | select(.status == "deploy" or .status == "missing"); .service as $s |
    ($manifest[0].images[$s].digest | type == "string" and test("^sha256:[0-9a-f]{64}$")))
' "$APP_PLAN" >/dev/null

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Applying a plan requires review; migrations run first and failures prevent all app releases.
# Check the expected outcome or safety condition for this regression scenario.
if REVIEW_CONFIRMED=false bash infra/deployment/apply-app-plan.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A plan without review confirmation was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^containerapp update ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "An unreviewed plan updated an app." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
REVIEW_CONFIRMED=true bash infra/deployment/apply-app-plan.sh > "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
[[ "$(grep -c '^containerapp update ' "$TEST_LOG")" == 1 ]]
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q '^containerapp update --name ca-pd-mortgage-products-api ' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q "^tag update .*pd-deployed-digest=$TEST_DIGEST" "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q "^tag update .*pd-bootstrap-digest=$TEST_DIGEST" "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
[[ "$(grep -n '^containerapp job start ' "$TEST_LOG" | cut -d: -f1)" -lt "$(grep -n '^containerapp update ' "$TEST_LOG" | cut -d: -f1)" ]]

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_JOB_STATUS=Failed REVIEW_CONFIRMED=true bash infra/deployment/apply-app-plan.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A failed bootstrap was accepted during plan application." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^containerapp update \|^tag update ' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Failed bootstrap allowed an app update or success tag." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Reject missing or drifted bootstrap artifacts and avoid rerunning a completed migration.
# Set up or clean the isolated resources required by this test scenario.
cp "$RELEASE_MANIFEST" "$test_dir/manifest-backup.json"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq 'del(.images["database-bootstrap"])' "$RELEASE_MANIFEST" > "$test_dir/manifest-new.json"
# Set up or clean the isolated resources required by this test scenario.
mv "$test_dir/manifest-new.json" "$RELEASE_MANIFEST"
# The outbox publisher is continuously running, so its release must not start a one-off job.
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if REVIEW_CONFIRMED=true bash infra/deployment/apply-app-plan.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A plan without a verified bootstrap image was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^containerapp update \|^containerapp job update ' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A missing bootstrap image allowed updates." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Set up or clean the isolated resources required by this test scenario.
mv "$test_dir/manifest-backup.json" "$RELEASE_MANIFEST"

# Reject stale plans, changed active revisions, outdated main and partial app failures.
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_JOB_IMAGE=test.azurecr.io/database-bootstrap:drift REVIEW_CONFIRMED=true \
  bash infra/deployment/apply-app-plan.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A changed bootstrap job was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^containerapp update \|^containerapp job update ' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A stale bootstrap plan allowed updates." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_JOB_ARG=drift REVIEW_CONFIRMED=true bash infra/deployment/apply-app-plan.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Changed bootstrap configuration was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^containerapp update \|^containerapp job update ' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Changed bootstrap configuration allowed updates." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_JOB_COMMIT=0000000000000000000000000000000000000000 \
  bash infra/deployment/plan-apps.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A non-ancestor bootstrap baseline was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Configure the test inputs or expected state for the scenario under test.
TEST_JOB_IMAGE="test.azurecr.io/database-bootstrap@$TEST_DIGEST" \
  TEST_JOB_COMMIT="$GITHUB_SHA" TEST_JOB_DIGEST="$TEST_DIGEST" \
  bash infra/deployment/plan-apps.sh > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '.bootstrapBuild == false' "$APP_PLAN" >/dev/null
# Configure the test inputs or expected state for the scenario under test.
TEST_JOB_IMAGE="test.azurecr.io/database-bootstrap@$TEST_DIGEST" \
  TEST_JOB_COMMIT="$GITHUB_SHA" TEST_JOB_DIGEST="$TEST_DIGEST" \
  BASE_SHA="$GITHUB_SHA" bash infra/deployment/build-images.sh > "$test_dir/output"
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
TEST_JOB_IMAGE="test.azurecr.io/database-bootstrap@$TEST_DIGEST" \
  TEST_JOB_COMMIT="$GITHUB_SHA" TEST_JOB_DIGEST="$TEST_DIGEST" REVIEW_CONFIRMED=true \
  bash infra/deployment/apply-app-plan.sh > "$test_dir/output"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^containerapp job update \|^containerapp job start ' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "An unchanged bootstrap was run." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
RELEASE_SERVICE=outbox-publisher RELEASE_COMMIT="$GITHUB_SHA" RELEASE_DIGEST="$TEST_DIGEST" \
  bash infra/deployment/deploy-image.sh > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q '^containerapp update --name ca-pd-mortgage-outbox-publisher ' "$TEST_LOG"
grep -q '^containerapp job update --name job-pd-mortgage-outbox-recovery ' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q '^tag update .*pd-deployed-commit=' "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^containerapp job start ' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A continuous publisher release started a one-off execution." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
 : > "$TEST_LOG"
if TEST_RECOVERY_SCHEDULE='0 0 * * *' RELEASE_SERVICE=outbox-publisher \
  RELEASE_COMMIT="$GITHUB_SHA" RELEASE_DIGEST="$TEST_DIGEST" \
  bash infra/deployment/deploy-image.sh > "$test_dir/output" 2>&1; then
  echo "A recovery job with an unexpected schedule was accepted." >&2
  exit 1
fi
if grep -q '^containerapp update \|^containerapp job update ' "$TEST_LOG"; then
  echo "A release changed resources after recovery validation failed." >&2
  exit 1
fi

# Run the target shell workflow against the isolated test fixtures.
bash infra/deployment/plan-apps.sh > "$test_dir/output"
# Configure the test inputs or expected state for the scenario under test.
BASE_SHA="$GITHUB_SHA" bash infra/deployment/build-images.sh > "$test_dir/output"

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_DRIFT_SERVICE=staff-web REVIEW_CONFIRMED=true bash infra/deployment/apply-app-plan.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A stale deployment plan was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^containerapp update ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "A stale plan updated an app." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_REVISION_DRIFT_SERVICE=staff-web REVIEW_CONFIRMED=true bash infra/deployment/apply-app-plan.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A changed active revision was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^containerapp update ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "A changed active revision allowed updates." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_MAIN_SHA=0000000000000000000000000000000000000000 REVIEW_CONFIRMED=true \
  bash infra/deployment/apply-app-plan.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A plan for an outdated main commit was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^containerapp update ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "An outdated plan updated an app." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Configure the test inputs or expected state for the scenario under test.
export TEST_UNVERIFIED_SERVICE=eligibility-api
# Run the target shell workflow against the isolated test fixtures.
bash infra/deployment/plan-apps.sh > "$test_dir/output"
# Configure the test inputs or expected state for the scenario under test.
BASE_SHA="$GITHUB_SHA" bash infra/deployment/build-images.sh > "$test_dir/output"
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_FAIL_SERVICE=eligibility-api REVIEW_CONFIRMED=true bash infra/deployment/apply-app-plan.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A failed app update was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
[[ "$(grep -c '^containerapp update ' "$TEST_LOG")" == 2 ]]
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q '^tag update --resource-id /app/ca-pd-mortgage-products-api ' "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^tag update --resource-id /app/ca-pd-mortgage-eligibility-api ' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "The failed app received a success tag." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Set up or exercise the behavior covered by this regression test.
unset TEST_UNVERIFIED_SERVICE

# A missing bootstrap job or app is surfaced in the plan rather than silently created.
# Configure the test inputs or expected state for the scenario under test.
TEST_JOB_MISSING=true bash infra/deployment/plan-apps.sh > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '.bootstrapBuild == true and .bootstrap.sourceImage == ""' "$APP_PLAN" >/dev/null
# Configure the test inputs or expected state for the scenario under test.
BASE_SHA="$GITHUB_SHA" bash infra/deployment/build-images.sh > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '.images["database-bootstrap"].digest != null' "$RELEASE_MANIFEST" >/dev/null

# Configure the test inputs or expected state for the scenario under test.
TEST_MISSING_SERVICE=staff-web bash infra/deployment/plan-apps.sh > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '.targets[] | select(.service == "staff-web" and .status == "missing")' "$APP_PLAN" >/dev/null
# Configure the test inputs or expected state for the scenario under test.
BASE_SHA="$GITHUB_SHA" bash infra/deployment/build-images.sh > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e '.images["staff-web"].digest != null' "$RELEASE_MANIFEST" >/dev/null
# Verify the resulting state and ensure this regression scenario behaves as expected.
jq -e --slurpfile manifest "$RELEASE_MANIFEST" '
  all(.targets[] | select(.status == "deploy" or .status == "missing"); .service as $s |
    ($manifest[0].images[$s].digest | type == "string" and test("^sha256:[0-9a-f]{64}$")))
' "$APP_PLAN" >/dev/null
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if REVIEW_CONFIRMED=true bash infra/deployment/apply-app-plan.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A plan with a missing app was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^containerapp update ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "A plan with a missing app updated an app." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi
# Set up or exercise the behavior covered by this regression test.
unset APP_PLAN TEST_BASELINE_ALL TEST_BASELINE_DIGEST TEST_BEHIND_SERVICE TEST_BEHIND_COMMIT

# The infrastructure-change path applies only the exact additive preview artifact.
# Configure the test inputs or expected state for the scenario under test.
export INFRA_RESULT="$test_dir/infra-preview.json"
# Configure the test inputs or expected state for the scenario under test.
INFRA_ACTION=preview bash infra/deployment/infrastructure-change.sh > "$test_dir/output"
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
TEST_WORKFLOW=.github/workflows/prototype-infrastructure.yml INFRA_ACTION=apply PREVIEW_RUN_ID=42 \
  bash infra/deployment/infrastructure-change.sh > "$test_dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q '^deployment group create ' "$TEST_LOG"

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_CHANGE=Modify INFRA_ACTION=preview bash infra/deployment/infrastructure-change.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A modification of an existing resource was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^deployment group create ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "Unsafe infrastructure was applied." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_CHANGE=NoChange INFRA_ACTION=preview bash infra/deployment/infrastructure-change.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Redeploying an existing resource was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_DIAGNOSTICS='[{"code":"Incomplete"}]' INFRA_ACTION=preview bash infra/deployment/infrastructure-change.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "An incomplete what-if result was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_CHANGE=Ignore TEST_WORKFLOW=.github/workflows/prototype-infrastructure.yml INFRA_ACTION=apply PREVIEW_RUN_ID=42 \
  bash infra/deployment/infrastructure-change.sh > "$test_dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A changed preview was accepted." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q '^deployment group create ' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "Changed infrastructure preview was applied." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi
# Report the test result or a focused failure reason to the test runner.
echo "Release tests passed."
