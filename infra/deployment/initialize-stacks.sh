#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail
# Adopt already deployed shared and application resources into owned Azure stacks.
# This establishes baselines; it does not build or change application images.
# Perform the next required step in deployment stack initialization.
cd "$(dirname "$0")/../.."
# Load shared helpers used by deployment stack initialization.
source infra/deployment/services.sh
source infra/deployment/mode-state.sh

# Fail fast when required configuration is unavailable for deployment stack initialization.
: "${AZURE_RESOURCE_GROUP:?Missing AZURE_RESOURCE_GROUP}"
# Fail fast when required configuration is unavailable for deployment stack initialization.
: "${DEPLOYMENT_FINGERPRINT_KEY:?Missing DEPLOYMENT_FINGERPRINT_KEY}"
DEPLOYMENT_MODE="$(mode_read)"
export DEPLOYMENT_MODE

# Keep generated stack parameters private because they contain deployment secrets.
# Perform the next required step in deployment stack initialization.
umask 077
# Capture the isolated working directory for temporary deployment artifacts for subsequent deployment stack initialization steps.
work="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-init-stacks.XXXXXXXX")"
# Remove the generated parameter file when initialization finishes or fails.
# Define a reusable operation for deployment stack initialization.
cleanup() {
  # Capture the exit status of the operation being handled for subsequent deployment stack initialization steps.
  local status=$?
  # Manage local files required by deployment stack initialization.
  rm -f -- "$work/parameters.json" || status=1
  # Manage local files required by deployment stack initialization.
  rmdir "$work" || status=1
  # Stop deployment stack initialization when the current validation or operation cannot safely continue.
  exit "$status"
}
# Coordinate a required shell operation in deployment stack initialization.
trap cleanup EXIT
# Adopt the already deployed foundation and resources so future changes are stack-managed.
# Capture the validated STACK PARAMETERS for subsequent deployment stack initialization steps.
export STACK_PARAMETERS="$work/parameters.json"
# Capture the validated STACK TARGET for subsequent deployment stack initialization steps.
STACK_TARGET=foundation bash infra/deployment/stack-parameters.sh
# Capture the validated ALLOW CREATE for subsequent deployment stack initialization steps.
ALLOW_CREATE=true bash infra/deployment/foundation-stack.sh

# Initialize every declared job and app from its current image so later plans can
# distinguish a verified deployed baseline from an unverified resource.
# Apply the deployment stack initialization step to every item in the declared set.
for service in "${job_services[@]}" "${app_services[@]}"; do
  # Gate deployment stack initialization on the prerequisite expressed in this condition.
  if [[ " ${job_services[*]} " == *" $service "* ]]; then
    # Capture the live application or job definition being checked before deployment for subsequent deployment stack initialization steps.
    app="$(az containerapp job show --resource-group "$AZURE_RESOURCE_GROUP" \
      --name "$(service_job_name "$service")" --output json)"
  # Handle the fallback path when the preceding prerequisite did not pass.
  else
    # Capture the live application or job definition being checked before deployment for subsequent deployment stack initialization steps.
    app="$(az containerapp show --resource-group "$AZURE_RESOURCE_GROUP" \
      --name "$(service_app_name "$service")" --output json)"
  fi
  # Capture the repository mapping for the selected service image for subsequent deployment stack initialization steps.
  image="$(jq -er '.properties.template.containers | select(length == 1) |
    .[0].image | select(type == "string" and length > 0)' <<< "$app")"
  apply_service_stack "$service" "$image" true
done

if [[ "${CREATE_IMMUTABLE_IMAGES:-false}" == true ]]; then
  : "${GITHUB_SHA:?Missing creation commit}"
  : "${RELEASE_MANIFEST:?Missing creation image manifest}"
  : "${BOOTSTRAP_EXECUTION_FILE:?Missing bootstrap execution receipt}"
  : "${AZURE_CONTAINER_REGISTRY:?Missing container registry}"
  if [[ ! "$GITHUB_SHA" =~ ^[0-9a-f]{40}$ || "$(git rev-parse HEAD)" != "$GITHUB_SHA" ]] ||
     ! jq -e --arg sha "$GITHUB_SHA" --arg registry "$AZURE_CONTAINER_REGISTRY" \
       '.commit == $sha and .registry == $registry and (.images | type == "object" and length == 8)' "$RELEASE_MANIFEST" >/dev/null; then
    echo "Creation provenance cannot be verified; image baselines were not recorded." >&2
    exit 1
  fi
  registry="$(az acr show --name "$AZURE_CONTAINER_REGISTRY" --resource-group "$AZURE_RESOURCE_GROUP" --query loginServer --output tsv)"
  [[ "$registry" =~ ^[A-Za-z0-9][A-Za-z0-9.-]+$ ]] || { echo "Invalid registry hostname." >&2; exit 1; }
  execution="$(cat "$BOOTSTRAP_EXECUTION_FILE")"
  [[ "$execution" =~ ^[A-Za-z0-9][A-Za-z0-9-]*$ ]] || { echo "Invalid bootstrap execution receipt." >&2; exit 1; }

  for service in "${job_services[@]}" "${app_services[@]}"; do
    repository="$(service_image "$service")"
    digest="$(jq -er --arg service "$service" --arg repository "$repository" \
      '.images[$service] | select(.repository == $repository) | .digest | select(test("^sha256:[0-9a-f]{64}$"))' "$RELEASE_MANIFEST")"
    image="$registry/$repository@$digest"
    az acr repository show --name "$AZURE_CONTAINER_REGISTRY" --image "$repository@$digest" --output none
    if [[ "$service" == database-bootstrap ]]; then
      job="$(service_job_name "$service")"
      resource="$(az containerapp job show --resource-group "$AZURE_RESOURCE_GROUP" --name "$job" --output json)"
      result="$(az containerapp job execution show --resource-group "$AZURE_RESOURCE_GROUP" \
        --name "$job" --job-execution-name "$execution" --output json)"
      if ! jq -e --arg image "$image" \
        '.properties.status == "Succeeded" and .properties.template.containers[0].image == $image' <<< "$result" >/dev/null; then
        echo "The recorded bootstrap execution did not succeed with the built image." >&2
        exit 1
      fi
    else
      app_name="$(service_app_name "$service")"
      resource="$(az containerapp show --resource-group "$AZURE_RESOURCE_GROUP" --name "$app_name" --output json)"
      revisions="$(az containerapp revision list --resource-group "$AZURE_RESOURCE_GROUP" --name "$app_name" --output json)"
      if ! jq -e --arg image "$image" \
        '[.[] | select(.properties.active == true)] | length == 1 and .[0].properties.template.containers[0].image == $image' <<< "$revisions" >/dev/null; then
        echo "$service does not have the expected active revision." >&2
        exit 1
      fi
    fi
    if ! jq -e --arg image "$image" \
      '.properties.template.containers | length == 1 and .[0].image == $image' <<< "$resource" >/dev/null; then
      echo "$service does not use the built image." >&2
      exit 1
    fi
  done

  for service in "${job_services[@]}" "${app_services[@]}"; do
    digest="$(jq -er --arg service "$service" '.images[$service].digest' "$RELEASE_MANIFEST")"
    if [[ "$service" == database-bootstrap ]]; then
      resource_id="$(az containerapp job show --resource-group "$AZURE_RESOURCE_GROUP" --name "$(service_job_name "$service")" --query id --output tsv)"
      az tag update --resource-id "$resource_id" --operation merge \
        --tags "pd-bootstrap-commit=$GITHUB_SHA" "pd-bootstrap-digest=$digest" --output none
    else
      resource_id="$(az containerapp show --resource-group "$AZURE_RESOURCE_GROUP" --name "$(service_app_name "$service")" --query id --output tsv)"
      az tag update --resource-id "$resource_id" --operation merge \
        --tags "pd-deployed-commit=$GITHUB_SHA" "pd-deployed-digest=$digest" --output none
    fi
  done
  echo "Verified creation image baselines recorded. The next reconciliation will verify the foundation and rerun bootstrap if required."
fi
# Provide the operator with status or guidance for stack initialization.
echo "Prototype deployment stack ownership initialized."
