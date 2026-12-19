#!/usr/bin/env bash
# Set up or exercise the behavior covered by this regression test.
set -euo pipefail
# Verify main-commit gating, migration ordering, per-app reconciliation and retired-stack cleanup.
# Set up or exercise the behavior covered by this regression test.
cd "$(dirname "$0")/../.."
# Configure the test inputs or expected state for the scenario under test.
dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-reconcile-test.XXXXXXXX")"
# Set up or clean the isolated resources required by this test scenario.
trap 'rm -f -- "$dir/az" "$dir/gh" "$dir/bash" "$dir/python3" "$dir/log" "$dir/output" "$dir/migrated" "$dir/sql-created"; rmdir "$dir"' EXIT

# Prepare the fixture or captured output used by the following regression checks.
cat > "$dir/gh" <<'MOCK'
#!/bin/bash
set -euo pipefail
if [[ "$*" == *"/git/ref/heads/main"* ]]; then echo "$GITHUB_SHA"; exit; fi
jq -cn --arg sha "$GITHUB_SHA" --arg result "${TEST_CI_RESULT:-success}" \
  '{workflow_runs:[{path:".github/workflows/ci.yml",head_branch:"main",event:"push",
    head_sha:$sha,status:"completed",conclusion:$result}]}'
MOCK
# Prepare the fixture or captured output used by the following regression checks.
cat > "$dir/az" <<'MOCK'
#!/bin/bash
set -euo pipefail
echo "az $*" >> "$TEST_LOG"
case "$*" in
  "account show --query id --output tsv") echo sub ;;
  "group show --name rg --output json")
    jq -cn --arg mode "${TEST_MODE:-cold}" \
      '{id:"/subscriptions/sub/resourceGroups/rg",tags:{"pd-deployment-mode":$mode}}' ;;
  "group show --name rg --query id --output tsv") echo /subscriptions/sub/resourceGroups/rg ;;
  "containerapp list --resource-group rg --output json") echo "${TEST_APPS:-[]}" ;;
  "containerapp job list --resource-group rg --output json") echo '[]' ;;
  "stack group list "*) echo '[{"name":"pd-foundation"},{"name":"pd-app-retired","tags":{"pd-owner":"mortgage-prototype","pd-target":"retired"}}]' ;;
  "stack group show "*) jq -cn --arg sha "$TEST_FOUNDATION_SHA" --arg migrated "$(cat "$TEST_DIR/migrated")" \
    '{id:"/foundation",tags:{"pd-template-sha":$sha,"pd-migrated-sha":$migrated}}' ;;
  "acr show "*) echo registry.example ;;
  "containerapp job show "*) echo '{"properties":{"template":{"containers":[{"image":"registry.example/database-bootstrap:latest"}]}}}' ;;
  "containerapp show "*) echo '{"properties":{"template":{"containers":[{"image":"registry.example/test:latest"}]}}}' ;;
  *) echo "Unexpected Azure command: $*" >&2; exit 1 ;;
esac
MOCK
# Prepare the fixture or captured output used by the following regression checks.
cat > "$dir/bash" <<'MOCK'
#!/bin/bash
set -euo pipefail
echo "helper $* ${STACK_TARGET:-} ${STACK_SERVICE:-} ${STACK_ACTION:-} ${RELEASE_SERVICE:-} ${ALLOW_CREATE:-} ${STACK_MIGRATED_SHA:-}" >> "$TEST_LOG"
case "$1" in
  infra/deployment/stack-parameters.sh)
    echo "mode ${STACK_TARGET:-} ${DEPLOYMENT_MODE:-unset}" >> "$TEST_LOG"
    if [[ "${TEST_FAIL_PARAMETERS_TARGET:-}" == "${STACK_TARGET:-}" ]]; then exit 1; fi
    if [[ "${STACK_TARGET:-}" == foundation ]]; then
      if [[ "${TEST_SQL_TRANSITION:-false}" == true &&
            ( "${TEST_SQL_STAYS_MISSING:-false}" == true || ! -f "$TEST_DIR/sql-created" ) ]]; then
        echo '{"parameters":{"createSqlServer":{"value":true}}}' > "$STACK_PARAMETERS"
      else
        echo '{"parameters":{"createSqlServer":{"value":false}}}' > "$STACK_PARAMETERS"
      fi
    else
      echo '{"applicationParameters":true}' > "$STACK_PARAMETERS"
    fi ;;
  infra/deployment/foundation-stack.sh)
    # Assert the foundation never receives overwritten application parameters.
    jq -e '.parameters.createSqlServer.value | type == "boolean"' "$STACK_PARAMETERS" >/dev/null
    create_sql="$(jq -r '.parameters.createSqlServer.value' "$STACK_PARAMETERS")"
    echo "foundation createSqlServer=$create_sql marker=${STACK_MIGRATED_SHA:-}" >> "$TEST_LOG"
    if [[ "$create_sql" == true ]]; then
      touch "$TEST_DIR/sql-created"
    fi
    if [[ -n "${STACK_MIGRATED_SHA:-}" ]]; then
      [[ "$create_sql" == false ]]
      printf '%s' "$STACK_MIGRATED_SHA" > "$TEST_DIR/migrated"
    fi
    ;;
  infra/deployment/plan-apps.sh)
    jq -cn --arg changed "${TEST_CHANGED_SERVICE:-}" --arg missing "${TEST_MISSING_SERVICE:-}" \
      --arg digest "$TEST_DIGEST" --arg bootstrap "${TEST_BOOTSTRAP_BUILD:-false}" --arg missing_job "${TEST_JOB_MISSING:-false}" '
      ["products-api","eligibility-api","mortgage-api","notifications-worker","outbox-publisher","mortgages-web","staff-web"] |
      {targets:map({service:.,status:(if . == $missing then "missing" elif . == $changed then "deploy" else "unchanged" end),
        sourceImage:("registry.example/" + . + "@" + $digest)}),
       bootstrapBuild:($bootstrap == "true" or $missing_job == "true"),
       bootstrap:{sourceImage:(if $missing_job == "true" then "" else "registry.example/database-bootstrap@" + $digest end),sourceDigest:$digest}}' > "$APP_PLAN" ;;
  infra/deployment/build-images.sh)
    if [[ "${TEST_FAIL_IMAGE_BUILD:-false}" == true ]]; then exit 1; fi
    jq -cn --arg sha "$GITHUB_SHA" --arg registry "$AZURE_CONTAINER_REGISTRY" --arg digest "$TEST_DIGEST" '
      {commit:$sha,registry:$registry,images:{
        "database-bootstrap":{repository:"database-bootstrap",digest:$digest},
        "outbox-publisher":{repository:"outbox-publisher",digest:$digest},
        "mortgage-api":{repository:"mortgages-api",digest:$digest},
        "staff-web":{repository:"mortgages-staff-web",digest:$digest}}}' > "$RELEASE_MANIFEST" ;;
  infra/deployment/app-stack.sh)
    if [[ "${TEST_FAIL_SERVICE:-}" == "${STACK_SERVICE:-}" ]]; then exit 1; fi ;;
  infra/deployment/deploy-image.sh)
    if [[ "${TEST_FAIL_BOOTSTRAP:-false}" == true && "$RELEASE_SERVICE" == database-bootstrap ]]; then exit 1; fi ;;
  infra/deployment/prototype-dns.sh)
    echo "dns ${DNS_ACTION:-}" >> "$TEST_LOG"
    if [[ "${TEST_FAIL_DNS_CHECK:-false}" == true && "${DNS_ACTION:-}" == check ]]; then exit 1; fi ;;
  infra/deployment/sync-staff-callbacks.sh) : ;;
  *) echo "Unexpected helper: $*" >&2; exit 1 ;;
esac
MOCK
cat > "$dir/python3" <<'MOCK'
#!/bin/bash
echo "python3 $*" >> "$TEST_LOG"
[[ "$*" == "infra/document-analysis/train-classifier.py" ]] && [[ "${TEST_FAIL_TRAINING:-false}" != true ]]
MOCK
# Set up or clean the isolated resources required by this test scenario.
chmod +x "$dir/gh" "$dir/az" "$dir/bash" "$dir/python3"
# Configure the test inputs or expected state for the scenario under test.
export PATH="$dir:$PATH" TEST_DIR="$dir" TEST_LOG="$dir/log"
# Configure the test inputs or expected state for the scenario under test.
export AZURE_SUBSCRIPTION_ID=sub AZURE_RESOURCE_GROUP=rg AZURE_CONTAINER_REGISTRY=registry
# Configure the test inputs or expected state for the scenario under test.
export AZURE_SQL_SERVER=sql AZURE_STORAGE_ACCOUNT=storage AZURE_CLIENT_ID=client
# Configure the test inputs or expected state for the scenario under test.
export MORTGAGE_API_CLIENT_ID=api STAFF_CLIENT_ID=staff STAFF_CLIENT_SECRET=staff-secret
# Configure the test inputs or expected state for the scenario under test.
export PRODUCTS_API_KEY=products-secret ELIGIBILITY_API_KEY=eligibility-secret
# Configure the test inputs or expected state for the scenario under test.
export DEPLOYMENT_FINGERPRINT_KEY=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
# Configure the test inputs or expected state for the scenario under test.
export GITHUB_REPOSITORY=owner/repo GITHUB_SHA=1111111111111111111111111111111111111111
# Configure the test inputs or expected state for the scenario under test.
export TEST_DIGEST=sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
# Configure the test inputs or expected state for the scenario under test.
export TEST_FOUNDATION_SHA=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb

# Changed and missing apps are planned, while unchanged database state avoids migration.
# Prepare the fixture or captured output used by the following regression checks.
printf '%s' "$TEST_FOUNDATION_SHA" > "$dir/migrated"
# A missing bootstrap job is restored and run before the foundation records migration state.
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
TEST_CHANGED_SERVICE=mortgage-api TEST_MISSING_SERVICE=staff-web /bin/bash infra/deployment/reconcile-prototype.sh > "$dir/output"
grep -q '^python3 infra/document-analysis/train-classifier.py$' "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q 'deploy-image.sh .*database-bootstrap' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "An unchanged database was migrated." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'deploy-image.sh .*mortgage-api' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'deploy-image.sh .*staff-web' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'app-stack.sh .*retired delete' "$TEST_LOG"

: > "$TEST_LOG"
PROTOTYPE_DNS_ZONE=prototype.example /bin/bash infra/deployment/reconcile-prototype.sh > "$dir/output"
grep -q 'No image changes detected; infrastructure and configuration checks still run.' "$dir/output"
grep -q '^helper infra/deployment/foundation-stack.sh' "$TEST_LOG"
grep -q 'app-stack.sh .* apply ' "$TEST_LOG"
check_line="$(grep -n '^dns check$' "$TEST_LOG" | cut -d: -f1)"
foundation_line="$(grep -n '^helper infra/deployment/foundation-stack.sh' "$TEST_LOG" | head -n 1 | cut -d: -f1)"
bind_line="$(grep -n '^dns bind$' "$TEST_LOG" | cut -d: -f1)"
callback_line="$(grep -n '^helper infra/deployment/sync-staff-callbacks.sh' "$TEST_LOG" | cut -d: -f1)"
[[ "$check_line" -lt "$foundation_line" && "$foundation_line" -lt "$bind_line" && "$bind_line" -lt "$callback_line" ]]
: > "$TEST_LOG"
if PROTOTYPE_DNS_ZONE=prototype.example TEST_FAIL_DNS_CHECK=true /bin/bash infra/deployment/reconcile-prototype.sh > "$dir/output" 2>&1; then
  echo "Reconciled after the DNS preflight failed." >&2; exit 1
fi
if grep -q '^helper infra/deployment/foundation-stack.sh' "$TEST_LOG"; then
  echo "Changed infrastructure after DNS preflight failed." >&2; exit 1
fi

: > "$TEST_LOG"
if TEST_FAIL_TRAINING=true /bin/bash infra/deployment/reconcile-prototype.sh > "$dir/output" 2>&1; then
  echo "Reconciliation continued after classifier training failed." >&2
  exit 1
fi
if grep -q 'helper infra/deployment/build-images.sh' "$TEST_LOG"; then
  echo "Images were built after classifier training failed." >&2
  exit 1
fi

: > "$TEST_LOG"
if TEST_FAIL_IMAGE_BUILD=true /bin/bash infra/deployment/reconcile-prototype.sh > "$dir/output" 2>&1; then
  echo "Reconciliation continued after an image build failed." >&2
  exit 1
fi
if grep -Eq 'helper infra/deployment/deploy-image.sh|app-stack.sh .* apply ' "$TEST_LOG"; then
  echo "Reconciliation changed apps or ran bootstrap after an image build failed." >&2
  exit 1
fi

# A mode change is passed to every app stack, including unchanged images.
: > "$TEST_LOG"
TEST_MODE=warm DEPLOYMENT_MODE=cold /bin/bash infra/deployment/reconcile-prototype.sh > "$dir/output"
for target in products-api eligibility-api mortgage-api mortgages-web staff-web; do
  grep -q "^mode $target warm$" "$TEST_LOG"
done
: > "$TEST_LOG"
if TEST_MODE=invalid /bin/bash infra/deployment/reconcile-prototype.sh > "$dir/output" 2>&1; then
  echo "Invalid saved deployment mode was accepted." >&2
  exit 1
fi
grep -q 'no valid pd-deployment-mode tag' "$dir/output"
if grep -q 'stack group create\|helper infra/deployment/foundation-stack.sh' "$TEST_LOG"; then
  echo "An invalid mode changed the prototype." >&2
  exit 1
fi
: > "$TEST_LOG"
if TEST_MODE=warm TEST_APPS='[{"name":"products-api","properties":{"template":{"scale":{"minReplicas":0,"maxReplicas":2}}}}]' \
  /bin/bash infra/deployment/reconcile-prototype.sh > "$dir/output" 2>&1; then
  echo "Replica settings inconsistent with the saved mode were accepted." >&2
  exit 1
fi
grep -q 'inconsistent with warm mode' "$dir/output"
if grep -q 'stack group create\|helper infra/deployment/foundation-stack.sh' "$TEST_LOG"; then
  echo "Inconsistent replica settings changed the prototype." >&2
  exit 1
fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
TEST_JOB_MISSING=true /bin/bash infra/deployment/reconcile-prototype.sh > "$dir/output"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'app-stack.sh .*database-bootstrap apply .*true' "$TEST_LOG"
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'deploy-image.sh .*database-bootstrap' "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
bootstrap_line="$(grep -n 'helper infra/deployment/deploy-image.sh .*database-bootstrap' "$TEST_LOG" | tail -n1 | cut -d: -f1)"
# Configure the test inputs or expected state for the scenario under test.
foundation_parameters_line="$(grep -n 'helper infra/deployment/stack-parameters.sh foundation' "$TEST_LOG" | tail -n1 | cut -d: -f1)"
# Configure the test inputs or expected state for the scenario under test.
foundation_marker_line="$(grep -n "helper infra/deployment/foundation-stack.sh .* $TEST_FOUNDATION_SHA$" "$TEST_LOG" | tail -n1 | cut -d: -f1)"
# Check the expected outcome or safety condition for this regression scenario.
[[ "$foundation_parameters_line" -lt "$bootstrap_line" && "$bootstrap_line" -lt "$foundation_marker_line" ]]

# A newly created SQL server must use stable existing-server parameters before migration.
: > "$TEST_LOG"
printf '%s' old > "$dir/migrated"
TEST_SQL_TRANSITION=true /bin/bash infra/deployment/reconcile-prototype.sh > "$dir/output"
grep -q '^foundation createSqlServer=true marker=$' "$TEST_LOG"
grep -q '^foundation createSqlServer=false marker=$' "$TEST_LOG"
grep -q "^foundation createSqlServer=false marker=$TEST_FOUNDATION_SHA$" "$TEST_LOG"
existing_foundation_line="$(grep -n '^foundation createSqlServer=false marker=$' "$TEST_LOG" | cut -d: -f1)"
bootstrap_line="$(grep -n 'helper infra/deployment/deploy-image.sh .*database-bootstrap' "$TEST_LOG" | tail -n1 | cut -d: -f1)"
[[ "$existing_foundation_line" -lt "$bootstrap_line" ]]

# An undiscoverable server after foundation deployment must block bootstrap.
: > "$TEST_LOG"
if TEST_SQL_TRANSITION=true TEST_SQL_STAYS_MISSING=true \
  /bin/bash infra/deployment/reconcile-prototype.sh > "$dir/output" 2>&1; then
  # Report a failure to enforce the SQL rediscovery check.
  echo "Missing SQL server did not stop reconciliation." >&2
  # Fail this regression scenario.
  exit 1
fi
# Confirm the workflow stopped before database migration.
if grep -q 'deploy-image.sh .*database-bootstrap' "$TEST_LOG"; then
  # Report a potentially unsafe bootstrap.
  echo "Bootstrap ran without a verified SQL server." >&2
  # Fail this regression scenario.
  exit 1
fi

# Migration failure blocks app changes; a later partial release retries without rerunning migration.
# Prepare the fixture or captured output used by the following regression checks.
printf '%s' old > "$dir/migrated"
# Untested commits are rejected before Azure or deployment helpers are invoked.
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_FAIL_BOOTSTRAP=true /bin/bash infra/deployment/reconcile-prototype.sh > "$dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A failed migration did not block deployment." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q 'app-stack.sh .*products-api' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Applications changed after a failed migration." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Initial stack ownership is created in dependency order: foundation before app jobs.
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_CHANGED_SERVICE=mortgage-api TEST_FAIL_SERVICE=mortgage-api \
  /bin/bash infra/deployment/reconcile-prototype.sh > "$dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "Expected a partial app failure." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Verify the resulting state and ensure this regression scenario behaves as expected.
grep -q 'deploy-image.sh .*database-bootstrap' "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
[[ "$(cat "$dir/migrated")" == "$TEST_FOUNDATION_SHA" ]]
# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Configure the test inputs or expected state for the scenario under test.
TEST_CHANGED_SERVICE=mortgage-api /bin/bash infra/deployment/reconcile-prototype.sh > "$dir/output"
# Check the expected outcome or safety condition for this regression scenario.
if grep -q 'deploy-image.sh .*database-bootstrap' "$TEST_LOG"; then
  # Report the test result or a focused failure reason to the test runner.
  echo "A completed migration was repeated on retry." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Check the expected outcome or safety condition for this regression scenario.
if TEST_CI_RESULT=failure /bin/bash infra/deployment/reconcile-prototype.sh > "$dir/output" 2>&1; then
  # Report the test result or a focused failure reason to the test runner.
  echo "An untested commit was deployed." >&2;
    # Fail this scenario immediately when its expected safety property is violated.
    exit 1
fi
# Check the expected outcome or safety condition for this regression scenario.
if grep -q 'helper\|az stack group' "$TEST_LOG"; then
  # Report the specific failure or outcome so the test cannot pass silently.
  echo "Untested commit changed Azure." >&2;
  # Fail this scenario immediately when its expected safety property is violated.
  exit 1; fi

# Set up or exercise the behavior covered by this regression test.
: > "$TEST_LOG"
# Set up or exercise the behavior covered by this regression test.
TEST_MODE=warm DEPLOYMENT_MODE=cold /bin/bash infra/deployment/initialize-stacks.sh > "$dir/output"
# Check the expected outcome or safety condition for this regression scenario.
[[ "$(grep -c 'helper infra/deployment/app-stack.sh' "$TEST_LOG")" == 8 ]]
for target in products-api eligibility-api mortgage-api mortgages-web staff-web; do
  grep -q "^mode $target warm$" "$TEST_LOG"
done
# Configure the test inputs or expected state for the scenario under test.
foundation_line="$(grep -n 'helper infra/deployment/foundation-stack.sh' "$TEST_LOG" | cut -d: -f1)"
# Configure the test inputs or expected state for the scenario under test.
bootstrap_line="$(grep -n 'helper infra/deployment/app-stack.sh .*database-bootstrap' "$TEST_LOG" | cut -d: -f1)"
# Check the expected outcome or safety condition for this regression scenario.
[[ "$foundation_line" -lt "$bootstrap_line" ]]

: > "$TEST_LOG"
if TEST_FAIL_PARAMETERS_TARGET=database-bootstrap /bin/bash infra/deployment/initialize-stacks.sh > "$dir/output" 2>&1; then
  echo "Stack initialization accepted failed bootstrap parameters." >&2
  exit 1
fi
if grep -q 'helper infra/deployment/app-stack.sh' "$TEST_LOG"; then
  echo "Stack initialization applied an app after parameter generation failed." >&2
  exit 1
fi
# Report the test result or a focused failure reason to the test runner.
echo "Prototype reconciliation orchestration tests passed."
