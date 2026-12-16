#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail
# Apply a reviewed app plan only after revalidating its CI artifacts and live state.
# This may run a database bootstrap before updating apps in declared dependency order.
# Perform the next required step in reviewed application deployment plan.
cd "$(dirname "$0")/../.."
# Load shared helpers used by reviewed application deployment plan.
source infra/deployment/services.sh

# Fail fast when required configuration is unavailable for reviewed application deployment plan.
: "${AZURE_SUBSCRIPTION_ID:?Missing AZURE_SUBSCRIPTION_ID}"
# Fail fast when required configuration is unavailable for reviewed application deployment plan.
: "${AZURE_RESOURCE_GROUP:?Missing AZURE_RESOURCE_GROUP}"
# Fail fast when required configuration is unavailable for reviewed application deployment plan.
: "${AZURE_CONTAINER_REGISTRY:?Missing AZURE_CONTAINER_REGISTRY}"
# Fail fast when required configuration is unavailable for reviewed application deployment plan.
: "${GITHUB_REPOSITORY:?Missing GITHUB_REPOSITORY}"
# Fail fast when required configuration is unavailable for reviewed application deployment plan.
: "${GITHUB_SHA:?Missing GITHUB_SHA}"
# Fail fast when required configuration is unavailable for reviewed application deployment plan.
: "${RELEASE_RUN_ID:?Missing RELEASE_RUN_ID}"

# Require explicit operator review before any migration or app update.
# Gate reviewed application deployment plan on the prerequisite expressed in this condition.
if [[ "${REVIEW_CONFIRMED:-false}" != true ]]; then
  # Provide the operator with status or guidance for reviewed application deployment plan.
  echo "Review the plan, migrations, infrastructure and compatibility before applying." >&2
  # Stop reviewed application deployment plan when the current validation or operation cannot safely continue.
  exit 1
fi
# Gate reviewed application deployment plan on the prerequisite expressed in this condition.
if [[ ! "$RELEASE_RUN_ID" =~ ^[0-9]+$ || ! "$GITHUB_SHA" =~ ^[0-9a-f]{40}$ ||
      # Perform the next required step in reviewed application deployment plan.
      ! "$GITHUB_REPOSITORY" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
  # Provide the operator with status or guidance for reviewed application deployment plan.
  echo "Invalid repository, commit or workflow run ID." >&2
  # Stop reviewed application deployment plan when the current validation or operation cannot safely continue.
  exit 1
fi
# Confirm Azure CLI is using the subscription configured for this deployment.
if [[ "$(az account show --query id --output tsv)" != "$AZURE_SUBSCRIPTION_ID" ]]; then
  # Provide the operator with status or guidance for reviewed application deployment plan.
  echo "Selected Azure subscription does not match the configured subscription." >&2
  # Stop reviewed application deployment plan when the current validation or operation cannot safely continue.
  exit 1
fi
# Bind the plan and image manifest to the successful CI run for current main.
# Capture the validated main sha for subsequent reviewed application deployment plan steps.
main_sha="$(gh api "repos/$GITHUB_REPOSITORY/git/ref/heads/main" --jq .object.sha)"
# Gate reviewed application deployment plan on the prerequisite expressed in this condition.
if [[ "$main_sha" != "$GITHUB_SHA" ]]; then
  # Provide the operator with status or guidance for reviewed application deployment plan.
  echo "Main changed after this workflow started; create and review a new plan." >&2
  # Stop reviewed application deployment plan when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the validated run for subsequent reviewed application deployment plan steps.
run="$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$RELEASE_RUN_ID")"
# Gate reviewed application deployment plan on the prerequisite expressed in this condition.
if ! jq -e --arg commit "$GITHUB_SHA" '
  .path == ".github/workflows/ci.yml" and .head_branch == "main" and
  (.event == "push" or .event == "workflow_dispatch") and
  .status == "completed" and .conclusion == "success" and .head_sha == $commit and
  (.run_attempt | type == "number" and . >= 1)
' <<< "$run" >/dev/null; then
  # Provide the operator with status or guidance for reviewed application deployment plan.
  echo "Select a successful build-and-test run for the current main commit." >&2
  # Stop reviewed application deployment plan when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the validated attempt for subsequent reviewed application deployment plan steps.
attempt="$(jq -er '.run_attempt' <<< "$run")"
# Capture the isolated working directory for temporary deployment artifacts for subsequent reviewed application deployment plan steps.
work="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-plan.XXXXXXXX")"
# Coordinate a required shell operation in reviewed application deployment plan.
trap 'rm -f -- "$work/app-plan.json" "$work/release-manifest.json"; rmdir "$work"' EXIT
# Apply or configure the GitHub state needed for reviewed application deployment plan.
gh run download "$RELEASE_RUN_ID" --repo "$GITHUB_REPOSITORY" \
  --name "app-plan-$attempt" --dir "$work"
# Apply or configure the GitHub state needed for reviewed application deployment plan.
gh run download "$RELEASE_RUN_ID" --repo "$GITHUB_REPOSITORY" \
  --name "release-manifest-$attempt" --dir "$work"
# Capture the validated plan for subsequent reviewed application deployment plan steps.
plan="$work/app-plan.json"
# Capture the validated manifest for subsequent reviewed application deployment plan steps.
manifest="$work/release-manifest.json"
# Capture the validated expected services for subsequent reviewed application deployment plan steps.
expected_services="$(printf '%s\n' "${app_services[@]}" | jq -R -s 'split("\n")[:-1]')"
# Reject missing apps before changing the database or any existing app.
# Gate reviewed application deployment plan on the prerequisite expressed in this condition.
if jq -e 'any(.targets[]; .status == "missing")' "$plan" >/dev/null; then
  # Provide the operator with status or guidance for reviewed application deployment plan.
  echo "The plan contains a missing app; create or repair it, then generate and review a new plan." >&2
  # Stop reviewed application deployment plan when the current validation or operation cannot safely continue.
  exit 1
fi
# Confirm Azure CLI is using the subscription configured for this deployment.
if ! jq -e --arg commit "$GITHUB_SHA" --arg subscription "$AZURE_SUBSCRIPTION_ID" \
  --arg group "$AZURE_RESOURCE_GROUP" --arg registry "$AZURE_CONTAINER_REGISTRY" \
  --argjson services "$expected_services" --slurpfile manifest "$manifest" '
  .commit == $commit and .subscription == $subscription and .resourceGroup == $group and
  .registry == $registry and $manifest[0].commit == $commit and $manifest[0].registry == $registry and
  (.bootstrapBuild | type == "boolean") and
  (.bootstrap.id | type == "string" and length > 0) and
  (.bootstrap.sourceImage | type == "string" and length > 0) and
  (.bootstrap.sourceCommit | type == "string") and
  (.bootstrap.sourceDigest | type == "string") and
  (.bootstrap.fingerprint | type == "string" and test("^[0-9a-f]{64}$")) and
  (if .bootstrapBuild then
    $manifest[0].images["database-bootstrap"].repository == "database-bootstrap" and
    ($manifest[0].images["database-bootstrap"].digest | type == "string" and test("^sha256:[0-9a-f]{64}$"))
   else true end) and
  ([.targets[].service] == $services) and
  all(.targets[];
    (.id | type == "string" and length > 0) and
    (.sourceImage | type == "string" and length > 0) and
    (.activeRevisions | type == "array") and
    (.sourceCommit | type == "string") and (.sourceDigest | type == "string") and
    (.status == "deploy" or .status == "unchanged") and
    (if .status == "deploy" then
      .service as $s |
      ($manifest[0].images[$s].digest | type == "string" and test("^sha256:[0-9a-f]{64}$"))
    else true end))
' "$plan" >/dev/null; then
  echo "The plan or image manifest is invalid or does not match the target environment." >&2
  # Stop reviewed application deployment plan when the current validation or operation cannot safely continue.
  exit 1
fi

# Verify the bootstrap job and every app/revision still match the reviewed snapshot.
# Capture the validated job for subsequent reviewed application deployment plan steps.
job="$(az containerapp job show --name "$(service_job_name database-bootstrap)" --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
# Capture the validated job fingerprint for subsequent reviewed application deployment plan steps.
job_fingerprint="$(bootstrap_fingerprint <<< "$job")"
# Gate reviewed application deployment plan on the prerequisite expressed in this condition.
if ! jq -e --slurpfile plan "$plan" '
  .id == $plan[0].bootstrap.id and
  (.properties.template.containers | length == 1 and .[0].image == $plan[0].bootstrap.sourceImage) and
  (.tags["pd-bootstrap-commit"] // "") == $plan[0].bootstrap.sourceCommit and
  (.tags["pd-bootstrap-digest"] // "") == $plan[0].bootstrap.sourceDigest
' <<< "$job" >/dev/null ||
   # Perform the next required step in reviewed application deployment plan.
   [[ "$job_fingerprint" != "$(jq -r '.bootstrap.fingerprint' "$plan")" ]]; then
  # Provide the operator with status or guidance for reviewed application deployment plan.
  echo "The bootstrap job changed since the plan was generated; create and review a new plan." >&2
  # Stop reviewed application deployment plan when the current validation or operation cannot safely continue.
  exit 1
fi
# Run migrations first; only proceed to application updates after successful completion.
# Gate reviewed application deployment plan on the prerequisite expressed in this condition.
if [[ "$(jq -r '.bootstrapBuild' "$plan")" == true ]]; then
  # Capture the validated bootstrap digest for subsequent reviewed application deployment plan steps.
  bootstrap_digest="$(jq -er '.images["database-bootstrap"].digest' "$manifest")"
  # Read or verify the Azure state needed for reviewed application deployment plan.
  az acr repository show --name "$AZURE_CONTAINER_REGISTRY" \
    --image "database-bootstrap@$bootstrap_digest" --output none
fi
# Apply the reviewed application deployment plan step to every item in the declared set.
for service in "${app_services[@]}"; do
  # Capture the validated expected for subsequent reviewed application deployment plan steps.
  expected="$(jq -ce --arg service "$service" '.targets[] | select(.service == $service)' "$plan")"
  # Capture the validated app name for subsequent reviewed application deployment plan steps.
  app_name="$(service_app_name "$service")"
  # Capture the live application or job definition being checked before deployment for subsequent reviewed application deployment plan steps.
  app="$(az containerapp show --name "$app_name" --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
  # Gate reviewed application deployment plan on the prerequisite expressed in this condition.
  if ! jq -e --argjson expected "$expected" '
    .id == $expected.id and
    .properties.configuration.activeRevisionsMode == "Single" and
    (.properties.template.containers | length == 1 and .[0].image == $expected.sourceImage) and
    (.tags["pd-deployed-commit"] // "") == $expected.sourceCommit and
    (.tags["pd-deployed-digest"] // "") == $expected.sourceDigest
  ' <<< "$app" >/dev/null; then
    # Provide the operator with status or guidance for reviewed application deployment plan.
    echo "$service changed since the plan was generated; create and review a new plan." >&2
    # Stop reviewed application deployment plan when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Capture the validated revisions for subsequent reviewed application deployment plan steps.
  revisions="$(az containerapp revision list --name "$app_name" --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
  # Gate reviewed application deployment plan on the prerequisite expressed in this condition.
  if ! jq -e --argjson expected "$expected" '
    type == "array" and
    ([.[] | select(.properties.active == true) |
      {name: .name, image: .properties.template.containers[0].image}] | sort_by(.name)) == $expected.activeRevisions
  ' <<< "$revisions" >/dev/null; then
    # Provide the operator with status or guidance for reviewed application deployment plan.
    echo "$service active revisions changed since the plan; create and review a new plan." >&2
    # Stop reviewed application deployment plan when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Gate reviewed application deployment plan on the prerequisite expressed in this condition.
  if [[ "$(jq -r '.status' <<< "$expected")" == deploy ]]; then
    # Capture the validated baseline for subsequent reviewed application deployment plan steps.
    baseline="$(jq -r '.sourceCommit' <<< "$expected")"
    # Gate reviewed application deployment plan on the prerequisite expressed in this condition.
    if [[ "$baseline" =~ ^[0-9a-f]{40}$ && "$baseline" != "$GITHUB_SHA" ]] &&
       # Perform the next required step in reviewed application deployment plan.
       ! git merge-base --is-ancestor "$baseline" "$GITHUB_SHA"; then
      # Provide the operator with status or guidance for reviewed application deployment plan.
      echo "$service would require a rollback; use the individual release workflow after review." >&2
      # Stop reviewed application deployment plan when the current validation or operation cannot safely continue.
      exit 1
    fi
    # Gate reviewed application deployment plan on the prerequisite expressed in this condition.
    if [[ "$service" == mortgage-api ]]; then
      # Perform the next required step in reviewed application deployment plan.
      verify_mortgage_identity "$app"
    fi
    # Capture the repository mapping for the selected service image for subsequent reviewed application deployment plan steps.
    image="$(service_image "$service")"
    # Capture the validated digest for subsequent reviewed application deployment plan steps.
    digest="$(jq -er --arg service "$service" '.images[$service].digest' "$manifest")"
    # Gate reviewed application deployment plan on the prerequisite expressed in this condition.
    if [[ "$(jq -r --arg service "$service" '.images[$service].repository' "$manifest")" != "$image" ]]; then
      # Provide the operator with status or guidance for reviewed application deployment plan.
      echo "Image repository does not match $service." >&2
      # Stop reviewed application deployment plan when the current validation or operation cannot safely continue.
      exit 1
    fi
    # Read or verify the Azure state needed for reviewed application deployment plan.
    az acr repository show --name "$AZURE_CONTAINER_REGISTRY" --image "$image@$digest" --output none
  fi
done

# Gate reviewed application deployment plan on the prerequisite expressed in this condition.
if [[ "$(jq -r '.bootstrapBuild' "$plan")" == true ]]; then
  # Provide the operator with status or guidance for reviewed application deployment plan.
  echo "Running the reviewed database bootstrap before application updates."
  # Capture the validated RELEASE SERVICE for subsequent reviewed application deployment plan steps.
  RELEASE_SERVICE=database-bootstrap bash infra/deployment/release-service.sh
fi
# Apply changed services sequentially; a later failure can leave earlier releases in place.
# Provide the operator with status or guidance for reviewed application deployment plan.
echo "Applying the reviewed app plan in dependency order. A failure may leave earlier apps updated."
# Apply the reviewed application deployment plan step to every item in the declared set.
for service in "${app_services[@]}"; do
  # Gate reviewed application deployment plan on the prerequisite expressed in this condition.
  if [[ "$(jq -r --arg service "$service" '.targets[] | select(.service == $service) | .status' "$plan")" == deploy ]]; then
    # Provide the operator with status or guidance for reviewed application deployment plan.
    echo "Deploying $service."
    # Capture the validated RELEASE SERVICE for subsequent reviewed application deployment plan steps.
    RELEASE_SERVICE="$service" ALLOW_ROLLBACK=false bash infra/deployment/release-service.sh
  fi
done
# Provide the operator with status or guidance for reviewed application deployment plan.
echo "Application plan completed. Verify revisions and end-to-end behaviour."
