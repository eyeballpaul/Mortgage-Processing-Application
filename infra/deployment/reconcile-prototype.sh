#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail
# Reconcile shared infrastructure and app stacks against the reviewed main commit.
# Bootstrap migrations run before changed app images; failures may leave partial updates.
# Perform the next required step in prototype infrastructure and application reconciliation.
cd "$(dirname "$0")/../.."
# Load shared helpers used by prototype infrastructure and application reconciliation.
source infra/deployment/services.sh
source infra/deployment/pipeline.sh
source infra/deployment/mode-state.sh

# Fail fast when required configuration is unavailable for prototype infrastructure and application reconciliation.
: "${AZURE_SUBSCRIPTION_ID:?Missing AZURE_SUBSCRIPTION_ID}"
# Fail fast when required configuration is unavailable for prototype infrastructure and application reconciliation.
: "${AZURE_RESOURCE_GROUP:?Missing AZURE_RESOURCE_GROUP}"
# Fail fast when required configuration is unavailable for prototype infrastructure and application reconciliation.
: "${AZURE_CONTAINER_REGISTRY:?Missing AZURE_CONTAINER_REGISTRY}"
# Fail fast when required configuration is unavailable for prototype infrastructure and application reconciliation.
: "${AZURE_SQL_SERVER:?Missing AZURE_SQL_SERVER}"
# Fail fast when required configuration is unavailable for prototype infrastructure and application reconciliation.
: "${AZURE_STORAGE_ACCOUNT:?Missing AZURE_STORAGE_ACCOUNT}"
# Fail fast when required configuration is unavailable for prototype infrastructure and application reconciliation.
: "${AZURE_CLIENT_ID:?Missing AZURE_CLIENT_ID}"
# Fail fast when required configuration is unavailable for prototype infrastructure and application reconciliation.
: "${MORTGAGE_API_CLIENT_ID:?Missing MORTGAGE_API_CLIENT_ID}"
# Fail fast when required configuration is unavailable for prototype infrastructure and application reconciliation.
: "${STAFF_CLIENT_ID:?Missing STAFF_CLIENT_ID}"
# Fail fast when required configuration is unavailable for prototype infrastructure and application reconciliation.
: "${STAFF_CLIENT_SECRET:?Missing STAFF_CLIENT_SECRET}"
# Fail fast when required configuration is unavailable for prototype infrastructure and application reconciliation.
: "${PRODUCTS_API_KEY:?Missing PRODUCTS_API_KEY}"
# Fail fast when required configuration is unavailable for prototype infrastructure and application reconciliation.
: "${ELIGIBILITY_API_KEY:?Missing ELIGIBILITY_API_KEY}"
# Fail fast when required configuration is unavailable for prototype infrastructure and application reconciliation.
: "${GITHUB_REPOSITORY:?Missing GITHUB_REPOSITORY}"
# Fail fast when required configuration is unavailable for prototype infrastructure and application reconciliation.
: "${GITHUB_SHA:?Missing GITHUB_SHA}"
# Fail fast when required configuration is unavailable for prototype infrastructure and application reconciliation.
: "${DEPLOYMENT_FINGERPRINT_KEY:?Missing DEPLOYMENT_FINGERPRINT_KEY}"

# Require the current main commit to have a successful CI run before using credentials.
# Gate prototype infrastructure and application reconciliation on the prerequisite expressed in this condition.
if [[ ! "$GITHUB_SHA" =~ ^[0-9a-f]{40}$ ||
      # Perform the next required step in prototype infrastructure and application reconciliation.
      ! "$GITHUB_REPOSITORY" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ||
      # Perform the next required step in prototype infrastructure and application reconciliation.
      ! "$DEPLOYMENT_FINGERPRINT_KEY" =~ ^[0-9a-fA-F]{64}$ ]]; then
  # Provide the operator with status or guidance for prototype infrastructure and application reconciliation.
  echo "Invalid repository, commit or deployment fingerprint key." >&2
  # Stop prototype infrastructure and application reconciliation when the current validation or operation cannot safely continue.
  exit 1
fi
# Gate prototype infrastructure and application reconciliation on the prerequisite expressed in this condition.
if [[ "$(gh api "repos/$GITHUB_REPOSITORY/git/ref/heads/main" --jq .object.sha)" != "$GITHUB_SHA" ]]; then
  # Provide the operator with status or guidance for prototype infrastructure and application reconciliation.
  echo "Main changed after this workflow started; run the deployment again." >&2
  # Stop prototype infrastructure and application reconciliation when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the validated runs for subsequent prototype infrastructure and application reconciliation steps.
runs="$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/ci.yml/runs?branch=main&event=push&status=success&head_sha=$GITHUB_SHA&per_page=10")"
# Gate prototype infrastructure and application reconciliation on the prerequisite expressed in this condition.
if ! jq -e --arg sha "$GITHUB_SHA" '
  .workflow_runs | type == "array" and any(.[];
    .path == ".github/workflows/ci.yml" and .head_branch == "main" and .event == "push" and
    .head_sha == $sha and .status == "completed" and .conclusion == "success")
' <<< "$runs" >/dev/null; then
  # Provide the operator with status or guidance for prototype infrastructure and application reconciliation.
  echo "The current main commit needs a successful push build and test run before deployment." >&2
  # Stop prototype infrastructure and application reconciliation when the current validation or operation cannot safely continue.
  exit 1
fi

DEPLOYMENT_MODE="$(mode_read)"
export DEPLOYMENT_MODE
echo "Preserving the existing $DEPLOYMENT_MODE mode for web apps and APIs."
if [[ -n "${PROTOTYPE_DNS_ZONE:-}" ]]; then
  DNS_ACTION=check bash infra/deployment/prototype-dns.sh
fi

# Keep stack parameters, plans and image manifests in a private temporary directory.
# Perform the next required step in prototype infrastructure and application reconciliation.
umask 077
# Capture the isolated working directory for temporary deployment artifacts for subsequent prototype infrastructure and application reconciliation steps.
work="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-reconcile.XXXXXXXX")"
# Define a reusable operation for prototype infrastructure and application reconciliation.
cleanup() {
  # Capture the exit status of the operation being handled for subsequent prototype infrastructure and application reconciliation steps.
  local status=$?
  # Manage local files required by prototype infrastructure and application reconciliation.
  rm -f -- "$work/parameters.json" "$work/foundation-parameters.json" "$work/plan.json" "$work/manifest.json" || status=1
  # Manage local files required by prototype infrastructure and application reconciliation.
  rmdir "$work" || status=1
  # Gate prototype infrastructure and application reconciliation on the prerequisite expressed in this condition.
  if [[ "$status" != 0 ]]; then
    # Provide the operator with status or guidance for prototype infrastructure and application reconciliation.
    echo "Reconciliation stopped; earlier changes or partial migrations may remain. Inspect the error and retry." >&2
  fi
  # Stop prototype infrastructure and application reconciliation when the current validation or operation cannot safely continue.
  exit "$status"
}
# Coordinate a required shell operation in prototype infrastructure and application reconciliation.
trap cleanup EXIT
# Capture the validated STACK PARAMETERS for subsequent prototype infrastructure and application reconciliation steps.
export STACK_PARAMETERS="$work/parameters.json"
# Capture the validated APP PLAN for subsequent prototype infrastructure and application reconciliation steps.
export APP_PLAN="$work/plan.json" RELEASE_MANIFEST="$work/manifest.json"

# Reconciliation assumes stack ownership was initialized and verifies it before mutation.
# Capture the current deployment-stack inventory for subsequent prototype infrastructure and application reconciliation steps.
stacks="$(az stack group list --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
# Gate prototype infrastructure and application reconciliation on the prerequisite expressed in this condition.
if ! jq -e '
  type == "array" and ([.[] | select(.name == "pd-foundation")] | length == 1) and
  all(.[]; (.name | type == "string") and
    (if (.name | startswith("pd-app-")) then
      .tags["pd-owner"] == "mortgage-prototype" and
      .tags["pd-target"] == (.name | ltrimstr("pd-app-")) and
      (.tags["pd-target"] | test("^[a-z][a-z0-9-]{0,40}$"))
     else true end))
' <<< "$stacks" >/dev/null; then
  # Provide the operator with status or guidance for prototype infrastructure and application reconciliation.
  echo "Deployment stack ownership is not initialized. Run a prototype creation action before reconciling changes." >&2
  # Stop prototype infrastructure and application reconciliation when the current validation or operation cannot safely continue.
  exit 1
fi
# Retry the prototype infrastructure and application reconciliation check until the remote or local state is ready.
while IFS= read -r target; do
  # Capture the validated STACK SERVICE for subsequent prototype infrastructure and application reconciliation steps.
  STACK_SERVICE="$target" STACK_ACTION=check bash infra/deployment/app-stack.sh
# Perform the next required step in prototype infrastructure and application reconciliation.
done < <(jq -r '.[] | select(.tags["pd-owner"] == "mortgage-prototype" and
  (.name | startswith("pd-app-"))) | .tags["pd-target"]' <<< "$stacks")

deployment_foundation() {
# Reconcile shared infrastructure, plan changed services, then build only needed images.
# Capture the validated STACK TARGET for subsequent prototype infrastructure and application reconciliation steps.
STACK_TARGET=foundation bash infra/deployment/stack-parameters.sh
# Perform the next required step in prototype infrastructure and application reconciliation.
bash infra/deployment/foundation-stack.sh
# If the first deployment created SQL, switch to its safe existing-server parameters
# before bootstrap so the migration marker refers to the stable foundation.
if jq -e '.parameters.createSqlServer.value == true' "$STACK_PARAMETERS" >/dev/null; then
  # Rediscover the server created by the foundation deployment.
  STACK_TARGET=foundation bash infra/deployment/stack-parameters.sh
  # Stop rather than reapply creation-only administrator settings to an existing server.
  if ! jq -e '.parameters.createSqlServer.value == false' "$STACK_PARAMETERS" >/dev/null; then
    # Report that the newly created SQL server could not be verified.
    echo "The SQL server was not found after foundation deployment; retry after verifying Azure." >&2
    # Prevent bootstrap and app releases against an uncertain foundation.
    exit 1
  fi
  # Apply the existing-server foundation before recording migration state.
  bash infra/deployment/foundation-stack.sh
fi
# Training is idempotent and fails closed on an uncertain previous operation.
echo "Preparing the fictional document classifier..."
python3 infra/document-analysis/train-classifier.py
# Preserve the exact foundation inputs while application parameters are generated.
cp -- "$STACK_PARAMETERS" "$work/foundation-parameters.json"
}

deployment_prepare_images() {
# Perform the next required step in prototype infrastructure and application reconciliation.
bash infra/deployment/plan-apps.sh
# Gate prototype infrastructure and application reconciliation on the prerequisite expressed in this condition.
if [[ ! -f "$APP_PLAN" ]]; then
  # Provide the operator with status or guidance for prototype infrastructure and application reconciliation.
  echo "The prototype could not be planned; run a prototype creation action before deploying changes." >&2
  # Stop prototype infrastructure and application reconciliation when the current validation or operation cannot safely continue.
  exit 1
fi
{
  echo '## Application image plan'
  echo '| Target | Decision | Reason |'
  echo '| --- | --- | --- |'
  jq -r '.targets[] | "| \(.service) | \(.status) | \(.reason // "not provided") |"' "$APP_PLAN"
  jq -r '"Database image: \(.bootstrapReason // "not provided")."' "$APP_PLAN"
  if jq -e 'all(.targets[]; .status == "unchanged") and .bootstrapBuild == false' "$APP_PLAN" >/dev/null; then
    echo 'No image changes detected; infrastructure and configuration checks still run.'
  fi
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
}

deployment_verify_images() {
# Gate prototype infrastructure and application reconciliation on the prerequisite expressed in this condition.
if ! jq -e --arg commit "$GITHUB_SHA" --arg registry "$AZURE_CONTAINER_REGISTRY" \
  '.commit == $commit and .registry == $registry and (.images | type == "object")' "$RELEASE_MANIFEST" >/dev/null; then
  # Provide the operator with status or guidance for prototype infrastructure and application reconciliation.
  echo "The image build manifest is invalid." >&2
  # Stop prototype infrastructure and application reconciliation when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the Azure Container Registry login server for image validation for subsequent prototype infrastructure and application reconciliation steps.
registry="$(az acr show --name "$AZURE_CONTAINER_REGISTRY" --resource-group "$AZURE_RESOURCE_GROUP" \
  --query loginServer --output tsv)"

# Resolve and validate the immutable image digest produced by this workflow's build.
# Define a reusable operation for prototype infrastructure and application reconciliation.
image_for_build() {
  # Capture the validated service for subsequent prototype infrastructure and application reconciliation steps.
  local service="$1" repository digest
  # Capture the validated repository for subsequent prototype infrastructure and application reconciliation steps.
  repository="$(service_image "$service")" || return 1
  # Gate prototype infrastructure and application reconciliation on the prerequisite expressed in this condition.
  if ! digest="$(jq -er --arg service "$service" --arg repository "$repository" '
    .images[$service] | select(.repository == $repository) |
    .digest | select(type == "string" and test("^sha256:[0-9a-f]{64}$"))' "$RELEASE_MANIFEST")"; then
    # Provide the operator with status or guidance for prototype reconciliation.
    echo "The image build manifest has no valid digest for $service." >&2
    # Stop prototype reconciliation when the current validation or operation cannot safely continue.
    return 1
  fi
  # Provide the operator with status or guidance for prototype reconciliation.
  printf '%s/%s@%s\n' "$registry" "$repository" "$digest"
}
}

deployment_bootstrap() {
# Ensure the bootstrap stack exists, run changed migrations, and mark the foundation only
# after the migration succeeds so retries do not repeat completed database work.
bootstrap_image="$(jq -r '.bootstrap.sourceImage' "$APP_PLAN")"
# Record state needed by subsequent steps in prototype reconciliation.
bootstrap_missing=false
# Gate prototype reconciliation on the prerequisite being checked here.
if [[ -z "$bootstrap_image" ]]; then
  # Record state needed by subsequent steps in prototype reconciliation.
  bootstrap_missing=true
  # Record state needed by subsequent steps in prototype reconciliation.
  bootstrap_image="$(image_for_build database-bootstrap)"
fi
# Record state needed by subsequent steps in prototype reconciliation.
apply_service_stack database-bootstrap "$bootstrap_image" "$bootstrap_missing"

# Record state needed by subsequent steps in prototype reconciliation.
foundation="$(az stack group show --resource-group "$AZURE_RESOURCE_GROUP" --name pd-foundation --output json)"
# Record state needed by subsequent steps in prototype reconciliation.
foundation_sha="$(jq -er '.tags["pd-template-sha"] | select(type == "string" and test("^[0-9a-f]{64}$"))' <<< "$foundation")"
# Record state needed by subsequent steps in prototype reconciliation.
migrated_sha="$(jq -r '.tags["pd-migrated-sha"] // ""' <<< "$foundation")"
# Gate prototype reconciliation on the prerequisite being checked here.
if [[ "$(jq -r '.bootstrapBuild' "$APP_PLAN")" == true || "$migrated_sha" != "$foundation_sha" ]]; then
  # Gate prototype reconciliation on the prerequisite being checked here.
  if [[ "$(jq -r '.bootstrapBuild' "$APP_PLAN")" == true ]]; then
    # Record state needed by subsequent steps in prototype reconciliation.
    bootstrap_image="$(image_for_build database-bootstrap)"
    # Record state needed by subsequent steps in prototype reconciliation.
    bootstrap_digest="${bootstrap_image##*@}"
  # Handle the alternate path when the preceding condition does not match.
  else
    # Record state needed by subsequent steps in prototype reconciliation.
    bootstrap_digest="$(jq -er '.bootstrap.sourceDigest | select(test("^sha256:[0-9a-f]{64}$"))' "$APP_PLAN")"
  fi
  # Record state needed by subsequent steps in prototype reconciliation.
  RELEASE_SERVICE=database-bootstrap RELEASE_COMMIT="$GITHUB_SHA" RELEASE_DIGEST="$bootstrap_digest" \
    bash infra/deployment/deploy-image.sh
  # Record migration only against the same foundation inputs applied before bootstrap.
  STACK_PARAMETERS="$work/foundation-parameters.json" STACK_MIGRATED_SHA="$foundation_sha" \
    bash infra/deployment/foundation-stack.sh
fi

}

deployment_apps() {
# Apply each app's stack, then release its digest when the plan requires an update.
for service in "${app_services[@]}"; do
  # Record state needed by subsequent steps in prototype reconciliation.
  status="$(jq -er --arg service "$service" '.targets[] | select(.service == $service) | .status' "$APP_PLAN")"
  case "$status" in
    # Perform the next required step in prototype reconciliation.
    missing)
      # Complete this separate operation before continuing the workflow.
      app_image="$(image_for_build "$service")";
        # Complete this separate operation before continuing the workflow.
        allow_create=true ;;
    # Perform the next required step in prototype reconciliation.
    deploy|unchanged)
      # Record state needed by subsequent steps in prototype reconciliation.
      app_image="$(jq -er --arg service "$service" '.targets[] | select(.service == $service) | .sourceImage' "$APP_PLAN")"
      # Record state needed by subsequent steps in prototype reconciliation.
      allow_create=false ;;
    # Perform the next required step in prototype reconciliation.
    *)
      # Give the operator the status needed to understand this branch.
      echo "Invalid plan status for $service." >&2;
        # Stop or report failure to the caller before later deployment steps run.
        exit 1 ;;
  esac
  # Record state needed by subsequent steps in prototype reconciliation.
  apply_service_stack "$service" "$app_image" "$allow_create"
  # Gate prototype reconciliation on the prerequisite being checked here.
  if [[ "$status" != unchanged ]]; then
    # Record state needed by subsequent steps in prototype reconciliation.
    built_image="$(image_for_build "$service")"
    # Record state needed by subsequent steps in prototype reconciliation.
    RELEASE_SERVICE="$service" RELEASE_COMMIT="$GITHUB_SHA" RELEASE_DIGEST="${built_image##*@}" \
      bash infra/deployment/deploy-image.sh
  fi
  # Gate prototype reconciliation on the prerequisite being checked here.
done

}

deployment_finish() {
if [[ -n "${PROTOTYPE_DNS_ZONE:-}" ]]; then
  DNS_ACTION=bind bash infra/deployment/prototype-dns.sh
fi
for service in "${app_services[@]}"; do
  if [[ "$service" == staff-web ]]; then
    bash infra/deployment/sync-staff-callbacks.sh
    break
  fi
done

# Delete only previously owned app stacks whose targets are no longer declared.
while IFS= read -r target; do
  # Record state needed by subsequent steps in prototype reconciliation.
  declared=false
  # Apply the prototype reconciliation step to each item in this declared set.
  for service in "${app_services[@]}" "${job_services[@]}"; do
    # Gate prototype reconciliation on the prerequisite being checked here.
    if [[ "$service" == "$target" ]]; then
      # Complete this separate operation before continuing the workflow.
      declared=true; break; fi
  done
  # Gate prototype reconciliation on the prerequisite being checked here.
  if [[ "$declared" != true ]]; then
    # Gate prototype reconciliation on the prerequisite being checked here.
    if [[ "$target" == staff-web ]]; then
      # Record state needed by subsequent steps in prototype reconciliation.
      STAFF_CALLBACK_ACTION=remove bash infra/deployment/sync-staff-callbacks.sh
    fi
    # Record state needed by subsequent steps in prototype reconciliation.
    STACK_SERVICE="$target" STACK_ACTION=delete bash infra/deployment/app-stack.sh
  fi
# Perform the next required step in prototype reconciliation.
done < <(jq -r '.[] | select(.tags["pd-owner"] == "mortgage-prototype" and
  (.name | startswith("pd-app-"))) | .tags["pd-target"] // empty' <<< "$stacks")

# Provide the operator with status or guidance for prototype reconciliation.
echo "Prototype reconciliation completed. Verify application behaviour and review Azure costs."
}

run_deployment_pipeline reconcile "$AZURE_CONTAINER_REGISTRY"
