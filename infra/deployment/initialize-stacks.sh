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
  # Record state needed by subsequent steps in stack initialization.
  STACK_TARGET="$service" STACK_IMAGE="$image" bash infra/deployment/stack-parameters.sh
  # Record state needed by subsequent steps in stack initialization.
  STACK_SERVICE="$service" STACK_ACTION=apply STACK_IMAGE="$image" ALLOW_CREATE=true \
    bash infra/deployment/app-stack.sh
done
# Provide the operator with status or guidance for stack initialization.
echo "Prototype deployment stack ownership initialized."
