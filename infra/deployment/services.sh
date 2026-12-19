#!/usr/bin/env bash

# Shared inventory and name/image/project mappings for deployment scripts.
# Keep these lists synchronized with the Bicep app and job templates.
# Capture the validated app services for subsequent shared service deployment mappings and checks steps.
app_services=(products-api eligibility-api mortgage-api notifications-worker outbox-publisher mortgages-web staff-web)
# Capture the validated job services for subsequent shared service deployment mappings and checks steps.
job_services=(database-bootstrap)

# Resolve the Azure Container Apps Job name for a deployment target.
# Define a reusable operation for shared service deployment mappings and checks.
service_job_name() {
  case "$1" in
    # Handle this input or result as a distinct branch of the workflow.
    database-bootstrap)
      # Give the operator the status needed to understand this branch.
      echo job-pd-mortgage-db-bootstrap ;;
    # Handle this input or result as a distinct branch of the workflow.
    *)
      # Give the operator the status needed to understand this branch.
      echo "Unknown job target: $1" >&2;
        # Stop or report failure to the caller before later deployment steps run.
        return 1 ;;
  esac
}

# Resolve the Azure Container App name, including intentionally different names.
# Define a reusable operation for shared service deployment mappings and checks.
service_app_name() {
  case "$1" in
    # Handle this input or result as a distinct branch of the workflow.
    products-api) echo ca-pd-mortgage-products-api ;;
    eligibility-api) echo ca-pd-mortgage-eligibility-api ;;
    mortgage-api) echo ca-pd-mortgage-api ;;
    notifications-worker) echo ca-pd-mortgage-notifications ;;
    outbox-publisher) echo ca-pd-mortgage-outbox-publisher ;;
    mortgages-web) echo ca-pd-mortgage-customer-web ;;
    staff-web) echo ca-pd-mortgage-staff-web ;;
    *) echo "$1" ;;
  esac
}

# Resolve the single shared Container Apps environment for every service.
# Define a reusable operation for shared service deployment mappings and checks.
service_environment_name() {
  case "$1" in
    # Handle this input or result as a distinct branch of the workflow.
    products-api|eligibility-api|mortgage-api|notifications-worker|outbox-publisher|mortgages-web|staff-web|database-bootstrap)
      # Provide the operator with status or guidance for shared service deployment mappings and checks.
      echo cae-pd-mortgage-prototype ;;
    # Handle this input or result as a distinct branch of the workflow.
    *)
      # Give the operator the status needed to understand this branch.
      echo "Unknown environment target: $1" >&2;
        # Stop or report failure to the caller before later deployment steps run.
        return 1 ;;
  esac
}

# Hash only the bootstrap settings that affect the launched job.
# Define a reusable operation for shared service deployment mappings and checks.
bootstrap_fingerprint() {
  # Extract or validate structured deployment state for shared service deployment mappings and checks.
  jq -Sc '{id, identity, properties: {
    environmentId: .properties.environmentId,
    configuration: .properties.configuration,
    template: .properties.template
  }}' | openssl dgst -sha256 | awk '{print $NF}'
}

# Map a deployable service key to its .NET project directory.
# Define a reusable operation for shared service deployment mappings and checks.
service_project() {
  case "$1" in
    # Handle this input or result as a distinct branch of the workflow.
    products-api)
      # Give the operator the status needed to understand this branch.
      echo PD.Products.Api ;;
    # Handle this input or result as a distinct branch of the workflow.
    eligibility-api)
      # Give the operator the status needed to understand this branch.
      echo PD.Eligibility.Api ;;
    # Handle this input or result as a distinct branch of the workflow.
    mortgage-api)
      # Give the operator the status needed to understand this branch.
      echo PD.Mortgages.Api ;;
    # Handle this input or result as a distinct branch of the workflow.
    mortgages-web)
      # Give the operator the status needed to understand this branch.
      echo PD.Mortgages.Customer.Web ;;
    # Handle this input or result as a distinct branch of the workflow.
    staff-web)
      # Give the operator the status needed to understand this branch.
      echo PD.Mortgages.Staff.Web ;;
    # Handle this input or result as a distinct branch of the workflow.
    notifications-worker)
      # Give the operator the status needed to understand this branch.
      echo PD.Notifications.Worker ;;
    # Handle this input or result as a distinct branch of the workflow.
    database-bootstrap)
      # Give the operator the status needed to understand this branch.
      echo PD.Mortgages.DatabaseBootstrap ;;
    # Handle this input or result as a distinct branch of the workflow.
    outbox-publisher)
      # Give the operator the status needed to understand this branch.
      echo PD.Mortgages.OutboxPublisher ;;
    # Handle this input or result as a distinct branch of the workflow.
    *)
      # Give the operator the status needed to understand this branch.
      echo "Unknown release target: $1" >&2;
        # Stop or report failure to the caller before later deployment steps run.
        return 1 ;;
  esac
}

# Map a service key to its ACR image repository.
# Define a reusable operation for shared service deployment mappings and checks.
service_image() {
  case "$1" in
    # Handle this input or result as a distinct branch of the workflow.
    mortgage-api)
      # Give the operator the status needed to understand this branch.
      echo mortgages-api ;;
    # Handle this input or result as a distinct branch of the workflow.
    staff-web)
      # Give the operator the status needed to understand this branch.
      echo mortgages-staff-web ;;
    # Handle this input or result as a distinct branch of the workflow.
    products-api|eligibility-api|mortgages-web|notifications-worker|database-bootstrap|outbox-publisher)
      # Give the operator the status needed to understand this branch.
      echo "$1" ;;
    # Handle this input or result as a distinct branch of the workflow.
    *)
      # Give the operator the status needed to understand this branch.
      echo "Unknown release target: $1" >&2;
        # Stop or report failure to the caller before later deployment steps run.
        return 1 ;;
  esac
}

build_service_image() {
  local service="$1" registry="$2" tag="$3" project image
  shift 3
  project="$(service_project "$service")" || return 1
  image="$(service_image "$service")" || return 1
  az acr build --registry "$registry" --image "$image:$tag" \
    --file "$project/Dockerfile" . "$@"
}

apply_service_stack() {
  local service="$1" image="$2" allow_create="$3"
  STACK_TARGET="$service" STACK_IMAGE="$image" bash infra/deployment/stack-parameters.sh || return 1
  STACK_SERVICE="$service" STACK_ACTION=apply STACK_IMAGE="$image" ALLOW_CREATE="$allow_create" \
    bash infra/deployment/app-stack.sh
}

run_bootstrap_job() {
  local job="$1" group="$2" execution status attempt
  execution="$(az containerapp job start --name "$job" --resource-group "$group" --query name --output tsv)" || return 1
  if [[ -z "$execution" || "$execution" == None ]]; then
    echo "The bootstrap job did not return an execution name." >&2
    return 1
  fi
  for ((attempt=1; attempt<=120; attempt++)); do
    status="$(az containerapp job execution show --name "$job" --resource-group "$group" \
      --job-execution-name "$execution" --query properties.status --output tsv)" || return 1
    case "$status" in
      Succeeded)
        if [[ -n "${BOOTSTRAP_EXECUTION_FILE:-}" ]]; then
          printf '%s\n' "$execution" > "$BOOTSTRAP_EXECUTION_FILE"
        fi
        return 0 ;;
      Failed|Stopped|Degraded)
        echo "Database bootstrap execution $execution ended with status $status. Inspect the job logs in Azure." >&2
        return 1 ;;
    esac
    sleep 15
  done
  echo "Database bootstrap execution $execution timed out; inspect Azure before retrying." >&2
  return 1
}

wait_for_web_readiness() {
  local url="$1" attempt
  for ((attempt=1; attempt<=60; attempt++)); do
    if curl --silent --show-error --fail --max-time 10 "$url/health/ready" >/dev/null; then
      return 0
    fi
    sleep 10
  done
  echo "Readiness check failed for $url. Inspect the Container App logs." >&2
  return 1
}

# Require the Mortgage API's separate-worker identity and settings before release.
# Define a reusable operation for shared service deployment mappings and checks.
verify_mortgage_identity() {
  # Capture the live application or job definition being checked before deployment for subsequent shared service deployment mappings and checks steps.
  local app="$1" identity identity_id identity_client
  # Capture the managed identity record being validated for subsequent shared service deployment mappings and checks steps.
  identity="$(az identity show --name mortgage-demo-env-mortgages --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
  # Capture the validated identity id for subsequent shared service deployment mappings and checks steps.
  identity_id="$(jq -er '.id | select(type == "string" and length > 0)' <<< "$identity")"
  # Capture the validated identity client for subsequent shared service deployment mappings and checks steps.
  identity_client="$(jq -er '.clientId | select(type == "string" and length > 0)' <<< "$identity")"
  # Gate shared service deployment mappings and checks on the prerequisite expressed in this condition.
  if ! jq -e --arg id "$identity_id" --arg client "$identity_client" '
    any((.identity.userAssignedIdentities // {}) | keys[]; ascii_downcase == ($id | ascii_downcase)) and
    any(.properties.template.containers[0].env[]?; .name == "AZURE_CLIENT_ID" and .value == $client) and
    any(.properties.template.containers[0].env[]?; .name == "Notifications__WorkerModel" and .value == "separate")
  ' <<< "$app" >/dev/null; then
    # Provide the operator with status or guidance for shared service deployment mappings and checks.
    echo "Mortgage API identity or separate-worker configuration is not ready; reconcile the application infrastructure before releasing this image." >&2
    # Stop shared service deployment mappings and checks when the current validation or operation cannot safely continue.
    return 1
  fi
}
