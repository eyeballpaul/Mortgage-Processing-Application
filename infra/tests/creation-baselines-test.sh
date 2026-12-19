#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."

dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-creation-baselines.XXXXXXXX")"
trap 'rm -f -- "$dir/az" "$dir/bash" "$dir/log" "$dir/output" "$dir/manifest.json" "$dir/manifest-backup.json" "$dir/execution"; rmdir "$dir"' EXIT

cat > "$dir/bash" <<'MOCK'
#!/bin/bash
set -euo pipefail
echo "helper $* ${STACK_TARGET:-} ${STACK_SERVICE:-} ${STACK_MIGRATED_SHA:-}" >> "$TEST_LOG"
case "$1" in
  infra/deployment/stack-parameters.sh) echo '{}' > "$STACK_PARAMETERS" ;;
  infra/deployment/foundation-stack.sh|infra/deployment/app-stack.sh) : ;;
  *) echo "Unexpected helper: $*" >&2; exit 1 ;;
esac
MOCK

cat > "$dir/az" <<'MOCK'
#!/bin/bash
set -euo pipefail
echo "az $*" >> "$TEST_LOG"
source infra/deployment/services.sh
command="$*"
case "$command" in
  "account show "*) echo sub ;;
  "group show --name rg --output json") echo '{"id":"/subscriptions/sub/resourceGroups/rg","tags":{"pd-deployment-mode":"cold"}}' ;;
  "containerapp list "*) echo '[]' ;;
  "acr show "*) echo registry.example ;;
  "acr repository show "*)
    if [[ "${TEST_MISSING_IMAGE:-false}" == true ]]; then exit 1; fi ;;
  "stack group show "*) echo bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ;;
  "containerapp job execution show "*)
    jq -cn --arg status "${TEST_EXECUTION_STATUS:-Succeeded}" --arg image "${TEST_EXECUTION_IMAGE:-registry.example/database-bootstrap@$TEST_DIGEST}" \
      '{properties:{status:$status,template:{containers:[{image:$image}]}}}' ;;
  "containerapp job show "*)
    if [[ "$*" == *"--query id"* ]]; then echo /job; else
      jq -cn --arg image "registry.example/database-bootstrap@$TEST_DIGEST" \
        '{id:"/job",properties:{template:{containers:[{image:$image}]}}}'
    fi ;;
  "containerapp show "*|"containerapp revision list "*)
    name=''
    while [[ $# -gt 0 ]]; do
      if [[ "$1" == --name ]]; then name="$2"; break; fi
      shift
    done
    for service in "${app_services[@]}"; do
      if [[ "$(service_app_name "$service")" == "$name" ]]; then repository="$(service_image "$service")"; break; fi
    done
    image="registry.example/$repository@$TEST_DIGEST"
    if [[ "${TEST_DRIFT:-}" == "$name" ]]; then image="registry.example/$repository:latest"; fi
    if [[ "$command" == *"--query id"* ]]; then
      echo "/app/$name"
    elif [[ "$command" == *"revision list"* ]]; then
      if [[ "${TEST_REVISION_DRIFT:-}" == "$name" ]]; then image="registry.example/$repository:latest"; fi
      jq -cn --arg image "$image" '[{properties:{active:true,template:{containers:[{image:$image}]}}}]'
    else
      jq -cn --arg name "$name" --arg image "$image" \
        '{id:("/app/" + $name),properties:{template:{containers:[{image:$image}]}}}'
    fi ;;
  "tag update "*) : ;;
  *) echo "Unexpected Azure command: $*" >&2; exit 1 ;;
esac
MOCK
chmod +x "$dir/az" "$dir/bash"
export PATH="$dir:$PATH" TEST_LOG="$dir/log"
export AZURE_RESOURCE_GROUP=rg AZURE_CONTAINER_REGISTRY=registry AZURE_SUBSCRIPTION_ID=sub
export DEPLOYMENT_FINGERPRINT_KEY=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
export GITHUB_SHA="$(git rev-parse HEAD)" CREATE_IMMUTABLE_IMAGES=true
export TEST_DIGEST=sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
export RELEASE_MANIFEST="$dir/manifest.json" BOOTSTRAP_EXECUTION_FILE="$dir/execution"
printf 'bootstrap-execution\n' > "$BOOTSTRAP_EXECUTION_FILE"
jq -n --arg sha "$GITHUB_SHA" --arg digest "$TEST_DIGEST" '{
  commit:$sha,registry:"registry",images:{
    "database-bootstrap":{repository:"database-bootstrap",digest:$digest},
    "products-api":{repository:"products-api",digest:$digest},
    "eligibility-api":{repository:"eligibility-api",digest:$digest},
    "mortgage-api":{repository:"mortgages-api",digest:$digest},
    "notifications-worker":{repository:"notifications-worker",digest:$digest},
    "outbox-publisher":{repository:"outbox-publisher",digest:$digest},
    "mortgages-web":{repository:"mortgages-web",digest:$digest},
    "staff-web":{repository:"mortgages-staff-web",digest:$digest}
  }}' > "$RELEASE_MANIFEST"

: > "$TEST_LOG"
/bin/bash infra/deployment/initialize-stacks.sh > "$dir/output"
[[ "$(grep -c '^az tag update ' "$TEST_LOG")" == 8 ]]
if grep -q '^helper infra/deployment/foundation-stack.sh .* [a-f0-9]\{64\}$' "$TEST_LOG"; then
  echo "Creation recorded an unverified foundation migration baseline." >&2
  exit 1
fi

for failure in drift revision bootstrap bootstrap-image missing-image bad-commit bad-digest missing-manifest missing-receipt; do
  : > "$TEST_LOG"
  unset TEST_DRIFT TEST_REVISION_DRIFT TEST_EXECUTION_STATUS TEST_EXECUTION_IMAGE TEST_MISSING_IMAGE
  cp "$RELEASE_MANIFEST" "$dir/manifest-backup.json"
  case "$failure" in
    drift) export TEST_DRIFT=ca-pd-mortgage-customer-web ;;
    revision) export TEST_REVISION_DRIFT=ca-pd-mortgage-customer-web ;;
    bootstrap) export TEST_EXECUTION_STATUS=Failed ;;
    bootstrap-image) export TEST_EXECUTION_IMAGE=registry.example/database-bootstrap:latest ;;
    missing-image) export TEST_MISSING_IMAGE=true ;;
    bad-commit) jq '.commit = "wrong"' "$dir/manifest-backup.json" > "$RELEASE_MANIFEST" ;;
    bad-digest) jq '.images["staff-web"].digest = "sha256:wrong"' "$dir/manifest-backup.json" > "$RELEASE_MANIFEST" ;;
    missing-manifest) rm -f -- "$RELEASE_MANIFEST" ;;
    missing-receipt) rm -f -- "$BOOTSTRAP_EXECUTION_FILE" ;;
  esac
  if /bin/bash infra/deployment/initialize-stacks.sh > "$dir/output" 2>&1; then
    echo "Unverified creation was accepted: $failure" >&2
    exit 1
  fi
  if grep -q '^az tag update ' "$TEST_LOG"; then
    echo "Recorded baselines before all creation checks passed: $failure" >&2
    exit 1
  fi
  mv "$dir/manifest-backup.json" "$RELEASE_MANIFEST"
  printf 'bootstrap-execution\n' > "$BOOTSTRAP_EXECUTION_FILE"
done
echo "Creation baseline tests passed."
