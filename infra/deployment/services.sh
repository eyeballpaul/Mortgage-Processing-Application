#!/usr/bin/env bash

# Shared inventory and name/image/project mappings for deployment scripts.
# Keep these lists synchronized with the Bicep app and job templates.
app_services=(products-api eligibility-api mortgage-api notifications-worker outbox-publisher mortgages-web staff-web)
job_services=(database-bootstrap)

# Resolve the Azure Container Apps Job name for a deployment target.
service_job_name() {
  case "$1" in
    database-bootstrap) echo mortgage-demo-env-bootstrap ;;
    *) echo "Unknown job target: $1" >&2; return 1 ;;
  esac
}

# Resolve the Azure Container App name, including intentionally different names.
service_app_name() {
  case "$1" in
    outbox-publisher) echo outbox-publisher ;;
    products-api|eligibility-api|mortgage-api|notifications-worker|mortgages-web|staff-web) echo "$1" ;;
    *) echo "$1" ;;
  esac
}

# Resolve the Container Apps environment according to the service's trust tier.
service_environment_name() {
  case "$1" in
    mortgages-web|staff-web) echo mortgage-demo-env ;;
    products-api|eligibility-api|mortgage-api|notifications-worker|outbox-publisher|database-bootstrap)
      echo mortgage-demo-env-internal ;;
    *) echo "Unknown environment target: $1" >&2; return 1 ;;
  esac
}

# Hash only the bootstrap settings that affect the launched job.
bootstrap_fingerprint() {
  jq -Sc '{id, identity, properties: {
    environmentId: .properties.environmentId,
    configuration: .properties.configuration,
    template: .properties.template
  }}' | openssl dgst -sha256 | awk '{print $NF}'
}

# Map a deployable service key to its .NET project directory.
service_project() {
  case "$1" in
    products-api) echo PD.Products.Api ;;
    eligibility-api) echo PD.Eligibility.Api ;;
    mortgage-api) echo PD.Mortgages.Api ;;
    mortgages-web) echo PD.Mortgages.Customer.Web ;;
    staff-web) echo PD.Mortgages.Staff.Web ;;
    notifications-worker) echo PD.Notifications.Worker ;;
    database-bootstrap) echo PD.Mortgages.DatabaseBootstrap ;;
    outbox-publisher) echo PD.Mortgages.OutboxPublisher ;;
    *) echo "Unknown release target: $1" >&2; return 1 ;;
  esac
}

# Map a service key to its ACR image repository.
service_image() {
  case "$1" in
    mortgage-api) echo mortgages-api ;;
    staff-web) echo mortgages-staff-web ;;
    products-api|eligibility-api|mortgages-web|notifications-worker|database-bootstrap|outbox-publisher) echo "$1" ;;
    *) echo "Unknown release target: $1" >&2; return 1 ;;
  esac
}

# Require the Mortgage API's separate-worker identity and settings before release.
verify_mortgage_identity() {
  local app="$1" identity identity_id identity_client
  identity="$(az identity show --name mortgage-demo-env-mortgages --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
  identity_id="$(jq -er '.id | select(type == "string" and length > 0)' <<< "$identity")"
  identity_client="$(jq -er '.clientId | select(type == "string" and length > 0)' <<< "$identity")"
  if ! jq -e --arg id "$identity_id" --arg client "$identity_client" '
    any((.identity.userAssignedIdentities // {}) | keys[]; ascii_downcase == ($id | ascii_downcase)) and
    any(.properties.template.containers[0].env[]?; .name == "AZURE_CLIENT_ID" and .value == $client) and
    any(.properties.template.containers[0].env[]?; .name == "Notifications__WorkerModel" and .value == "separate")
  ' <<< "$app" >/dev/null; then
    echo "Mortgage API identity or separate-worker configuration is not ready; reconcile the application infrastructure before releasing this image." >&2
    return 1
  fi
}
