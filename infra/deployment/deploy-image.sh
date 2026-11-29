#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail
# Apply one verified immutable image digest to a prototype job or app.
# The bootstrap target runs to completion; application targets are revision-checked.
# Perform the next required step in single-service image release workflow.
cd "$(dirname "$0")/../.."
# Load shared helpers used by single-service image release workflow.
source infra/deployment/services.sh

# Fail fast when required configuration is unavailable for single-service image release workflow.
: "${AZURE_SUBSCRIPTION_ID:?Missing AZURE_SUBSCRIPTION_ID}"
# Fail fast when required configuration is unavailable for single-service image release workflow.
: "${AZURE_RESOURCE_GROUP:?Missing AZURE_RESOURCE_GROUP}"
# Fail fast when required configuration is unavailable for single-service image release workflow.
: "${AZURE_CONTAINER_REGISTRY:?Missing AZURE_CONTAINER_REGISTRY}"
# Fail fast when required configuration is unavailable for single-service image release workflow.
: "${RELEASE_SERVICE:?Missing RELEASE_SERVICE}"
# Fail fast when required configuration is unavailable for single-service image release workflow.
: "${RELEASE_COMMIT:?Missing RELEASE_COMMIT}"
# Fail fast when required configuration is unavailable for single-service image release workflow.
: "${RELEASE_DIGEST:?Missing RELEASE_DIGEST}"

# Gate single-service image release workflow on the prerequisite expressed in this condition.
if [[ ! "$RELEASE_COMMIT" =~ ^[0-9a-f]{40}$ || ! "$RELEASE_DIGEST" =~ ^sha256:[0-9a-f]{64}$ ]]; then
  # Provide the operator with status or guidance for single-service image release workflow.
  echo "Invalid release commit or image digest." >&2
  # Stop single-service image release workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Confirm Azure CLI is using the subscription configured for this deployment.
if [[ "$(az account show --query id --output tsv)" != "$AZURE_SUBSCRIPTION_ID" ]]; then
  # Provide the operator with status or guidance for single-service image release workflow.
  echo "Selected Azure subscription does not match the configured subscription." >&2
  # Stop single-service image release workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the repository mapping for the selected service image for subsequent single-service image release workflow steps.
image="$(service_image "$RELEASE_SERVICE")"
# Read or verify the Azure state needed for single-service image release workflow.
az acr repository show --name "$AZURE_CONTAINER_REGISTRY" --image "$image@$RELEASE_DIGEST" --output none
# Capture the Azure Container Registry login server for image validation for subsequent single-service image release workflow steps.
registry="$(az acr show --name "$AZURE_CONTAINER_REGISTRY" --resource-group "$AZURE_RESOURCE_GROUP" \
  --query loginServer --output tsv)"
# Gate single-service image release workflow on the prerequisite expressed in this condition.
if [[ ! "$registry" =~ ^[A-Za-z0-9][A-Za-z0-9.-]+$ ]]; then
  # Provide the operator with status or guidance for single-service image release workflow.
  echo "The configured registry did not return a valid login server." >&2
  # Stop single-service image release workflow when the current validation or operation cannot safely continue.
  exit 1
fi

# Bootstrap releases update and execute the migration job, then record its digest.
# Gate single-service image release workflow on the prerequisite expressed in this condition.
if [[ "$RELEASE_SERVICE" == database-bootstrap ]]; then
  # Capture the validated job for subsequent single-service image release workflow steps.
  job=mortgage-demo-env-bootstrap
  # Capture the validated job id for subsequent single-service image release workflow steps.
  job_id="$(az containerapp job show --name "$job" --resource-group "$AZURE_RESOURCE_GROUP" --query id --output tsv)"
  # Gate single-service image release workflow on the prerequisite expressed in this condition.
  if [[ -z "$job_id" || "$job_id" == None ]]; then
    # Provide the operator with status or guidance for single-service image release workflow.
    echo "The existing bootstrap job was not found." >&2
    # Stop single-service image release workflow when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Apply or configure the Azure state needed for single-service image release workflow.
  az containerapp job update --name "$job" --resource-group "$AZURE_RESOURCE_GROUP" \
    --image "$registry/$image@$RELEASE_DIGEST" --output none
  # Capture the validated execution for subsequent single-service image release workflow steps.
  execution="$(az containerapp job start --name "$job" --resource-group "$AZURE_RESOURCE_GROUP" \
    --query name --output tsv)"
  # Gate single-service image release workflow on the prerequisite expressed in this condition.
  if [[ -z "$execution" || "$execution" == None ]]; then
    # Provide the operator with status or guidance for single-service image release workflow.
    echo "The bootstrap job did not return an execution name." >&2
    # Stop single-service image release workflow when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Capture the validated succeeded for subsequent single-service image release workflow steps.
  succeeded=false
  # Apply the single-service image release workflow step to every item in the declared set.
  for ((attempt=1; attempt<=120; attempt++)); do
    # Capture the exit status of the operation being handled for subsequent single-service image release workflow steps.
    status="$(az containerapp job execution show --name "$job" --resource-group "$AZURE_RESOURCE_GROUP" \
      --job-execution-name "$execution" --query properties.status --output tsv)"
    case "$status" in
      # Handle this input or result as a distinct branch of the workflow.
      Succeeded)
        # Complete this separate operation before continuing the workflow.
        succeeded=true; break ;;
      # Handle this input or result as a distinct branch of the workflow.
      Failed|Stopped|Degraded)
        # Provide the operator with status or guidance for single-service image release workflow.
        echo "Bootstrap execution $execution ended with status $status." >&2
        # Stop single-service image release workflow when the current validation or operation cannot safely continue.
        exit 1 ;;
    esac
    # Coordinate a required shell operation in single-service image release workflow.
    sleep 15
  done
  # Gate single-service image release workflow on the prerequisite expressed in this condition.
  if [[ "$succeeded" != true ]]; then
    # Provide the operator with status or guidance for single-service image release workflow.
    echo "Bootstrap execution $execution timed out; inspect Azure before retrying." >&2
    # Stop single-service image release workflow when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Apply or configure the Azure state needed for single-service image release workflow.
  az tag update --resource-id "$job_id" --operation merge \
    --tags "pd-bootstrap-commit=$RELEASE_COMMIT" "pd-bootstrap-digest=$RELEASE_DIGEST" --output none
  # Provide the operator with status or guidance for single-service image release workflow.
  echo "Database bootstrap completed. Check migration compatibility before updating applications."
  # Stop single-service image release workflow when the current validation or operation cannot safely continue.
  exit 0
fi

# Validate app ownership and rollback direction before updating its image.
# Capture the validated app name for subsequent single-service image release workflow steps.
app_name="$(service_app_name "$RELEASE_SERVICE")"
# Capture the live application or job definition being checked before deployment for subsequent single-service image release workflow steps.
app="$(az containerapp show --name "$app_name" --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
# Capture the validated app id for subsequent single-service image release workflow steps.
app_id="$(jq -er '.id | select(type == "string" and length > 0)' <<< "$app")"
# Gate single-service image release workflow on the prerequisite expressed in this condition.
if [[ "$RELEASE_SERVICE" == mortgage-api ]]; then
  # Perform the next required step in single-service image release workflow.
  verify_mortgage_identity "$app"
fi
# Capture the current deployment-stack details for ownership validation for subsequent single-service image release workflow steps.
current="$(jq -r '.tags["pd-deployed-commit"] // ""' <<< "$app")"
# Gate single-service image release workflow on the prerequisite expressed in this condition.
if [[ "$current" =~ ^[0-9a-f]{40}$ && "$current" != "$RELEASE_COMMIT" ]] &&
   # Perform the next required step in single-service image release workflow.
   ! git merge-base --is-ancestor "$current" "$RELEASE_COMMIT" &&
   # Perform the next required step in single-service image release workflow.
   [[ "${ALLOW_ROLLBACK:-false}" != true ]]; then
  # Provide the operator with status or guidance for single-service image release workflow.
  echo "The selected commit is not a descendant of the deployed commit. Explicitly approve a rollback after reviewing database compatibility." >&2
  # Stop single-service image release workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Update the image and wait until exactly one active revision uses the requested digest.
# Apply or configure the Azure state needed for single-service image release workflow.
az containerapp update --name "$app_name" --resource-group "$AZURE_RESOURCE_GROUP" \
  --image "$registry/$image@$RELEASE_DIGEST" --output none
# Capture the validated revision ready for subsequent single-service image release workflow steps.
revision_ready=false
# Apply the single-service image release workflow step to every item in the declared set.
for ((attempt=1; attempt<=60; attempt++)); do
  # Capture the validated revisions for subsequent single-service image release workflow steps.
  revisions="$(az containerapp revision list --name "$app_name" --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
  # Gate single-service image release workflow on the prerequisite expressed in this condition.
  if jq -e --arg image "$registry/$image@$RELEASE_DIGEST" '
    type == "array" and ([.[] | select(.properties.active == true)] |
      length == 1 and .[0].properties.template.containers[0].image == $image)
  ' <<< "$revisions" >/dev/null; then
    # Capture the validated revision ready for subsequent single-service image release workflow steps.
    revision_ready=true
    # Perform the next required step in single-service image release workflow.
    break
  fi
  # Coordinate a required shell operation in single-service image release workflow.
  sleep 10
done
# Gate single-service image release workflow on the prerequisite expressed in this condition.
if [[ "$revision_ready" != true ]]; then
  # Provide the operator with status or guidance for single-service image release workflow.
  echo "The selected image did not become the sole active revision; inspect Azure before retrying." >&2
  # Stop single-service image release workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Public web apps also need an external readiness check before success is recorded.
# Gate single-service image release workflow on the prerequisite expressed in this condition.
if [[ "$RELEASE_SERVICE" == mortgages-web || "$RELEASE_SERVICE" == staff-web ]]; then
  # Capture the validated hostname for subsequent single-service image release workflow steps.
  hostname="$(az containerapp show --name "$RELEASE_SERVICE" --resource-group "$AZURE_RESOURCE_GROUP" \
    --query properties.configuration.ingress.fqdn --output tsv)"
  # Gate single-service image release workflow on the prerequisite expressed in this condition.
  if [[ ! "$hostname" =~ ^[A-Za-z0-9][A-Za-z0-9.-]*$ ]]; then
    # Provide the operator with status or guidance for single-service image release workflow.
    echo "The updated app did not return a valid ingress hostname." >&2
    # Stop single-service image release workflow when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Capture the validated ready for subsequent single-service image release workflow steps.
  ready=false
  # Apply the single-service image release workflow step to every item in the declared set.
  for ((attempt=1; attempt<=60; attempt++)); do
    # Gate single-service image release workflow on the prerequisite expressed in this condition.
    if curl --silent --show-error --fail --max-time 10 "https://$hostname/health/ready" >/dev/null; then
      # Capture the validated ready for subsequent single-service image release workflow steps.
      ready=true
      # Perform the next required step in single-service image release workflow.
      break
    fi
    # Coordinate a required shell operation in single-service image release workflow.
    sleep 10
  done
  # Gate single-service image release workflow on the prerequisite expressed in this condition.
  if [[ "$ready" != true ]]; then
    # Provide the operator with status or guidance for single-service image release workflow.
    echo "The updated app did not pass its public readiness check." >&2
    # Stop single-service image release workflow when the current validation or operation cannot safely continue.
    exit 1
  fi
fi
# Apply or configure the Azure state needed for single-service image release workflow.
az tag update --resource-id "$app_id" --operation merge \
  --tags "pd-deployed-commit=$RELEASE_COMMIT" "pd-deployed-digest=$RELEASE_DIGEST" --output none
# Provide the operator with status or guidance for single-service image release workflow.
echo "Applied $RELEASE_SERVICE image from commit $RELEASE_COMMIT. Verify its revision and application behaviour in Azure."
