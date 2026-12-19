#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail

# Deploy or reconcile the prototype's shared foundation, database bootstrap job and apps.
# Interactive, private-config and automated modes share preflight and deployment logic.
# Perform the next required step in prototype deployment and prerequisite checks.
cd "$(dirname "$0")/.."
# Load shared helpers used by prototype deployment and prerequisite checks.
source infra/deployment/services.sh
source infra/deployment/pipeline.sh
source infra/deployment/resend-settings.sh
source infra/deployment/deployment-mode.sh
source infra/deployment/mode-state.sh
echo "Deploying web apps and APIs in $DEPLOYMENT_MODE mode."

# Apply the prototype deployment and prerequisite checks step to every item in the declared set.
for command in az jq openssl curl; do
  # Verify that each required command-line tool is installed before continuing.
  if ! command -v "$command" >/dev/null 2>&1; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "Missing required command: $command" >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
done

# Capture the validated AZURE EXTENSION USE DYNAMIC INSTALL for subsequent prototype deployment and prerequisite checks steps.
export AZURE_EXTENSION_USE_DYNAMIC_INSTALL=no
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if ! az containerapp job execution show --help >/dev/null; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "Azure CLI Container Apps commands are unavailable. Update Azure CLI or install the containerapp extension." >&2
  # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
  exit 1
fi

# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if ! az account show --output none; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "Sign in with 'az login' and select your subscription with 'az account set' before running this script." >&2
  # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
  exit 1
fi

# Capture the validated automated for subsequent prototype deployment and prerequisite checks steps.
automated="${AUTOMATED_DEPLOYMENT:-false}"
if [[ "${CREATE_IMMUTABLE_IMAGES:-false}" == true ]]; then
  : "${GITHUB_SHA:?Immutable creation requires a GitHub commit}"
  : "${RELEASE_MANIFEST:?Immutable creation requires an image manifest path}"
  : "${BOOTSTRAP_EXECUTION_FILE:?Immutable creation requires a bootstrap execution path}"
  if [[ "$automated" != true || ! "$GITHUB_SHA" =~ ^[0-9a-f]{40}$ ||
        "$(git rev-parse HEAD)" != "$GITHUB_SHA" ||
        -n "$(git status --porcelain --untracked-files=all)" ||
        -e "$RELEASE_MANIFEST" || -e "$BOOTSTRAP_EXECUTION_FILE" ]]; then
    echo "Immutable creation requires a clean automated checkout and unused manifest paths." >&2
    exit 1
  fi
fi
# Capture the validated setup config for subsequent prototype deployment and prerequisite checks steps.
setup_config="${PROTOTYPE_SETUP_CONFIG:-}"
identity_count=0
for value in "${CUSTOMER_IDENTITY_TENANT_ID:-}" "${CUSTOMER_IDENTITY_CLIENT_ID:-}" \
  "${CUSTOMER_IDENTITY_INSTANCE:-}" "${CUSTOMER_IDENTITY_CLIENT_SECRET:-}"; do
  [[ -z "$value" ]] || ((identity_count+=1))
done
if [[ "$identity_count" != 0 && "$identity_count" != 4 ]]; then
  echo "Configure all four CUSTOMER_IDENTITY settings, or leave all four unset." >&2
  exit 1
fi
if [[ -n "${PROTOTYPE_DEMO_CUSTOMER_OBJECT_ID:-}" ]]; then
  guid='^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
  if [[ ! "${CUSTOMER_IDENTITY_TENANT_ID:-}" =~ $guid || ! "$PROTOTYPE_DEMO_CUSTOMER_OBJECT_ID" =~ $guid ||
        "${CUSTOMER_IDENTITY_TENANT_ID:-}" == 00000000-0000-0000-0000-000000000000 ||
        "$PROTOTYPE_DEMO_CUSTOMER_OBJECT_ID" == 00000000-0000-0000-0000-000000000000 ]]; then
    echo "Demo customer seeding requires valid non-empty customer tenant and object IDs." >&2
    exit 1
  fi
fi
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$automated" == true && -n "$setup_config" ]]; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "PROTOTYPE_SETUP_CONFIG cannot be used with AUTOMATED_DEPLOYMENT." >&2
  # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
  exit 1
fi

# Local setup entry points pass a mode-0600 JSON file so secrets are not sent
# as command-line arguments or through a simulated interactive prompt stream.
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ -n "$setup_config" ]]; then
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if [[ ! -f "$setup_config" || -L "$setup_config" || ! -r "$setup_config" ]]; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "The local setup configuration must be a readable regular file, not a symlink." >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Protect secrets even when a caller supplied a file outside the local wrappers.
  # Manage local files required by prototype deployment and prerequisite checks.
  chmod 600 "$setup_config"
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if ! jq -e '
    type == "object" and .confirmed == true and
    (.subscriptionId | type == "string" and length > 0) and
    (.tenantId | type == "string" and length > 0) and
    (.resourceGroup | type == "string" and length > 0) and
    (.location | type == "string" and length > 0) and
    (.registry | type == "string" and length > 0) and
    (.sqlServer | type == "string" and length > 0) and
    (.storageAccount | type == "string" and length > 0) and
    (.mortgageApiClientId | type == "string" and length > 0) and
    (.staffClientId | type == "string" and length > 0) and
    (.staffClientSecret | type == "string" and length > 0) and
    (.productsApiKey | type == "string" and length > 0) and
    (.eligibilityApiKey | type == "string" and length > 0) and
    .configureGitHub == true and
    (.githubRepository | type == "string" and length > 0)
  ' "$setup_config" >/dev/null; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "The local setup configuration is missing, unreadable, or invalid." >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
fi

# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$automated" == true ]]; then
  # Fail fast when required configuration is unavailable for prototype deployment and prerequisite checks.
  : "${AZURE_CLIENT_ID:?Missing AZURE_CLIENT_ID}"
  # Fail fast when required configuration is unavailable for prototype deployment and prerequisite checks.
  : "${AZURE_SUBSCRIPTION_ID:?Missing AZURE_SUBSCRIPTION_ID}"
  # Fail fast when required configuration is unavailable for prototype deployment and prerequisite checks.
  : "${AZURE_RESOURCE_GROUP:?Missing AZURE_RESOURCE_GROUP}"
  # Fail fast when required configuration is unavailable for prototype deployment and prerequisite checks.
  : "${AZURE_CONTAINER_REGISTRY:?Missing AZURE_CONTAINER_REGISTRY}"
  # Fail fast when required configuration is unavailable for prototype deployment and prerequisite checks.
  : "${AZURE_SQL_SERVER:?Missing AZURE_SQL_SERVER}"
  # Fail fast when required configuration is unavailable for prototype deployment and prerequisite checks.
  : "${AZURE_STORAGE_ACCOUNT:?Missing AZURE_STORAGE_ACCOUNT}"
  # Fail fast when required configuration is unavailable for prototype deployment and prerequisite checks.
  : "${MORTGAGE_API_CLIENT_ID:?Missing MORTGAGE_API_CLIENT_ID}"
  # Fail fast when required configuration is unavailable for prototype deployment and prerequisite checks.
  : "${STAFF_CLIENT_ID:?Missing STAFF_CLIENT_ID}"
  # Fail fast when required configuration is unavailable for prototype deployment and prerequisite checks.
  : "${STAFF_CLIENT_SECRET:?Missing STAFF_CLIENT_SECRET}"
  # Fail fast when required configuration is unavailable for prototype deployment and prerequisite checks.
  : "${PRODUCTS_API_KEY:?Missing PRODUCTS_API_KEY}"
  # Fail fast when required configuration is unavailable for prototype deployment and prerequisite checks.
  : "${ELIGIBILITY_API_KEY:?Missing ELIGIBILITY_API_KEY}"
  # Capture the validated principal id for subsequent prototype deployment and prerequisite checks steps.
  principal_id="$(az ad sp show --id "$AZURE_CLIENT_ID" --query id --output tsv)"
  # Capture the validated principal type for subsequent prototype deployment and prerequisite checks steps.
  principal_type=ServicePrincipal
# Handle the fallback path when the preceding prerequisite did not pass.
else
  # Capture the validated principal id for subsequent prototype deployment and prerequisite checks steps.
  principal_id="$(az ad signed-in-user show --query id --output tsv)"
  # Capture the validated principal type for subsequent prototype deployment and prerequisite checks steps.
  principal_type=User
fi
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ -z "$principal_id" || "$principal_id" == "None" ]]; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "Could not resolve the signed-in deployment principal." >&2
  # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the validated subscription name for subsequent prototype deployment and prerequisite checks steps.
subscription_name="$(az account show --query name --output tsv)"
# Capture the Azure subscription selected for this operation for subsequent prototype deployment and prerequisite checks steps.
subscription_id="$(az account show --query id --output tsv)"
# Capture the Entra tenant selected for this operation for subsequent prototype deployment and prerequisite checks steps.
tenant_id="$(az account show --query tenantId --output tsv)"
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ -n "$setup_config" ]] &&
  # Perform the next required step in prototype deployment and prerequisite checks.
  { [[ "$subscription_id" != "$(jq -er '.subscriptionId' "$setup_config")" ]] ||
    # Perform the next required step in prototype deployment and prerequisite checks.
    [[ "$tenant_id" != "$(jq -er '.tenantId' "$setup_config")" ]]; }; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "The selected Azure subscription or tenant does not match the setup configuration." >&2
  # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
  exit 1
fi
# Provide the operator with status or guidance for prototype deployment and prerequisite checks.
echo "Selected subscription: $subscription_name ($subscription_id)"
# Provide the operator with status or guidance for prototype deployment and prerequisite checks.
echo "This deployment creates billable resources. An Azure budget does not cap spending."
# Provide the operator with status or guidance for prototype deployment and prerequisite checks.
echo "Azure SQL free-offer databases become unavailable for the rest of the month when their free compute is exhausted."
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$automated" == true ]]; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "This script does not pause resources. Run the delete workflow when finished."
# Handle the fallback path when the preceding prerequisite did not pass.
else
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "This script does not pause resources. Delete the resource group when finished if you do not need its data."
fi

# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$automated" == true ]]; then
  # Confirm Azure CLI is using the subscription configured for this deployment.
  if [[ "$subscription_id" != "$AZURE_SUBSCRIPTION_ID" ]]; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "The selected Azure subscription does not match AZURE_SUBSCRIPTION_ID." >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Capture the target Azure resource group for this operation for subsequent prototype deployment and prerequisite checks steps.
  resource_group="$AZURE_RESOURCE_GROUP"
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
elif [[ -n "$setup_config" ]]; then
  # Capture the target Azure resource group for this operation for subsequent prototype deployment and prerequisite checks steps.
  resource_group="$(jq -er '.resourceGroup' "$setup_config")"
# Handle the fallback path when the preceding prerequisite did not pass.
else
  # Collect the operator input required to continue prototype deployment and prerequisite checks.
  read -r -p "Resource group name (existing or new): " resource_group
fi
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ -z "$resource_group" ]]; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "A resource group name is required." >&2
  # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the validated group exists for subsequent prototype deployment and prerequisite checks steps.
group_exists="$(az group exists --name "$resource_group" --output tsv)"
case "$group_exists" in
  # Handle this input or result as a distinct branch of the workflow.
  true)
    # Capture the Azure region selected for the deployment for subsequent prototype deployment and prerequisite checks steps.
    location="$(az group show --name "$resource_group" --query location --output tsv)"
    # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
    if [[ -n "$setup_config" && "$location" != "$(jq -er '.location' "$setup_config")" ]]; then
      # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
      echo "The existing resource group's region does not match the setup configuration." >&2
      # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
      exit 1
    fi
    ;;
  # Handle this input or result as a distinct branch of the workflow.
  false)
    # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
    if [[ "$automated" == true ]]; then
      # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
      echo "The persistent resource group is missing; complete one-time setup before running the workflow." >&2
      # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
      exit 1
    fi
    # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
    if [[ -n "$setup_config" ]]; then
      # Capture the Azure region selected for the deployment for subsequent prototype deployment and prerequisite checks steps.
      location="$(jq -er '.location' "$setup_config")"
    # Handle the fallback path when the preceding prerequisite did not pass.
    else
      # Collect the operator input required to continue prototype deployment and prerequisite checks.
      read -r -p "Region for the new resource group [uksouth]: " location
      # Capture the Azure region selected for the deployment for subsequent prototype deployment and prerequisite checks steps.
      location="${location:-uksouth}"
    # Perform the next required step in prototype deployment and prerequisite checks.
    fi ;;
  # Handle this input or result as a distinct branch of the workflow.
  *)
    # Give the operator the status needed to understand this branch.
    echo "Could not determine whether the resource group exists." >&2;
      # Stop or report failure to the caller before later deployment steps run.
      exit 1 ;;
esac
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$automated" == true ]]; then
  # Capture the Azure Container Registry login server for image validation for subsequent prototype deployment and prerequisite checks steps.
  registry="$AZURE_CONTAINER_REGISTRY"
  # Capture the validated sql server for subsequent prototype deployment and prerequisite checks steps.
  sql_server="$AZURE_SQL_SERVER"
  # Capture the validated storage for subsequent prototype deployment and prerequisite checks steps.
  storage="$AZURE_STORAGE_ACCOUNT"
  # Capture the validated api client id for subsequent prototype deployment and prerequisite checks steps.
  api_client_id="$MORTGAGE_API_CLIENT_ID"
  # Capture the validated staff client id for subsequent prototype deployment and prerequisite checks steps.
  staff_client_id="$STAFF_CLIENT_ID"
  # Capture the validated staff secret for subsequent prototype deployment and prerequisite checks steps.
  staff_secret="$STAFF_CLIENT_SECRET"
  # Capture the validated products key for subsequent prototype deployment and prerequisite checks steps.
  products_key="$PRODUCTS_API_KEY"
  # Capture the validated eligibility key for subsequent prototype deployment and prerequisite checks steps.
  eligibility_key="$ELIGIBILITY_API_KEY"
  # Perform the next required step in prototype deployment and prerequisite checks.
  unset STAFF_CLIENT_SECRET PRODUCTS_API_KEY ELIGIBILITY_API_KEY
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
elif [[ -n "$setup_config" ]]; then
  # Capture the Azure Container Registry login server for image validation for subsequent prototype deployment and prerequisite checks steps.
  registry="$(jq -er '.registry' "$setup_config")"
  # Capture the validated sql server for subsequent prototype deployment and prerequisite checks steps.
  sql_server="$(jq -er '.sqlServer' "$setup_config")"
  # Capture the validated storage for subsequent prototype deployment and prerequisite checks steps.
  storage="$(jq -er '.storageAccount' "$setup_config")"
  # Capture the validated api client id for subsequent prototype deployment and prerequisite checks steps.
  api_client_id="$(jq -er '.mortgageApiClientId' "$setup_config")"
  # Capture the validated staff client id for subsequent prototype deployment and prerequisite checks steps.
  staff_client_id="$(jq -er '.staffClientId' "$setup_config")"
  # Capture the validated staff secret for subsequent prototype deployment and prerequisite checks steps.
  staff_secret="$(jq -er '.staffClientSecret' "$setup_config")"
  # Capture the validated products key for subsequent prototype deployment and prerequisite checks steps.
  products_key="$(jq -er '.productsApiKey' "$setup_config")"
  # Capture the validated eligibility key for subsequent prototype deployment and prerequisite checks steps.
  eligibility_key="$(jq -er '.eligibilityApiKey' "$setup_config")"
# Handle the fallback path when the preceding prerequisite did not pass.
else
  # Capture the validated suffix for subsequent prototype deployment and prerequisite checks steps.
  suffix="$(python3 -c 'import secrets; print(f"{secrets.randbelow(10000):04d}")')"
  # Collect the operator input required to continue prototype deployment and prerequisite checks.
  read -r -p "Container registry name [crpdmortgageprototype$suffix]: " registry
  # Capture the Azure Container Registry login server for image validation for subsequent prototype deployment and prerequisite checks steps.
  registry="${registry:-crpdmortgageprototype$suffix}"
  # Collect the operator input required to continue prototype deployment and prerequisite checks.
  read -r -p "SQL server name [sql-pd-mortgage-prototype-$suffix]: " sql_server
  # Capture the validated sql server for subsequent prototype deployment and prerequisite checks steps.
  sql_server="${sql_server:-sql-pd-mortgage-prototype-$suffix}"
  # Collect the operator input required to continue prototype deployment and prerequisite checks.
  read -r -p "Storage account name [stpdmortgagedocs$suffix]: " storage
  # Capture the validated storage for subsequent prototype deployment and prerequisite checks steps.
  storage="${storage:-stpdmortgagedocs$suffix}"
  # Collect the operator input required to continue prototype deployment and prerequisite checks.
  read -r -p "Mortgage API application (client) ID: " api_client_id
  # Collect the operator input required to continue prototype deployment and prerequisite checks.
  read -r -p "Staff web application (client) ID: " staff_client_id
  # Collect the operator input required to continue prototype deployment and prerequisite checks.
  read -r -s -p "Staff web client secret value: " staff_secret
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "Enter two different API keys (32-128 letters, digits, underscores or hyphens)."
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "Generate each with 'openssl rand -hex 32' and retain them securely for retries."
  # Collect the operator input required to continue prototype deployment and prerequisite checks.
  read -r -s -p "Products API key: " products_key
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo
  # Collect the operator input required to continue prototype deployment and prerequisite checks.
  read -r -s -p "Eligibility API key: " eligibility_key
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo
fi

# An absent key leaves manual customer dependency checks disabled.
operator_health_key="${OPERATOR_HEALTH_KEY:-}"
if [[ -n "$operator_health_key" && ! "$operator_health_key" =~ ^[0-9a-fA-F]{64}$ ]]; then
  echo "OPERATOR_HEALTH_KEY must be 32 random bytes encoded as hexadecimal." >&2
  exit 1
fi

# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ -z "$api_client_id" || -z "$staff_client_id" || -z "$staff_secret" ]]; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "Both client IDs and the staff secret are required." >&2
  # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
  exit 1
fi
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ ! "$products_key" =~ ^[A-Za-z0-9_-]{32,128}$ || ! "$eligibility_key" =~ ^[A-Za-z0-9_-]{32,128}$ || "$products_key" == "$eligibility_key" ]]; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "The API keys must be different and each contain 32-128 permitted characters." >&2
  # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
  exit 1
fi

# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$automated" == true ]]; then
  # Capture the validated configure github for subsequent prototype deployment and prerequisite checks steps.
  configure_github=preconfigured
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
elif [[ -n "$setup_config" ]]; then
  # Capture the validated configure github for subsequent prototype deployment and prerequisite checks steps.
  configure_github=true
# Handle the fallback path when the preceding prerequisite did not pass.
else
  # Collect the operator input required to continue prototype deployment and prerequisite checks.
  read -r -p "Configure the existing GitHub deployment identity and repository variables? [Y/n]: " configure_github
  case "$configure_github" in
    # Perform the next required step in prototype deployment and prerequisite checks.
    ""|y|Y|yes|YES) configure_github=true ;;
    # Handle this input or result as a distinct branch of the workflow.
    n|N|no|NO)
      # Complete this separate operation before continuing the workflow.
      configure_github=false ;;
    # Handle this input or result as a distinct branch of the workflow.
    *)
      # Give the operator the status needed to understand this branch.
      echo "Answer yes or no." >&2;
        # Stop or report failure to the caller before later deployment steps run.
        exit 1 ;;
  esac
fi
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$configure_github" == true ]]; then
  # Verify that each required command-line tool is installed before continuing.
  if ! command -v gh >/dev/null 2>&1; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "GitHub CLI (gh) is required for automatic GitHub setup. Install and sign in, or rerun and choose no for manual setup." >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Capture the validated GH HOST for subsequent prototype deployment and prerequisite checks steps.
  export GH_HOST=github.com
  # Read or verify the GitHub state needed for prototype deployment and prerequisite checks.
  gh auth status --hostname github.com
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if [[ -n "$setup_config" ]]; then
    # Capture the GitHub repository that will receive deployment configuration for subsequent prototype deployment and prerequisite checks steps.
    github_repo="$(jq -er '.githubRepository' "$setup_config")"
  # Handle the fallback path when the preceding prerequisite did not pass.
  else
    # Collect the operator input required to continue prototype deployment and prerequisite checks.
    read -r -p "GitHub repository (owner/name): " github_repo
  fi
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if [[ ! "$github_repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "Enter a GitHub repository as owner/name." >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Capture the GitHub repository that will receive deployment configuration for subsequent prototype deployment and prerequisite checks steps.
  github_repo="$(gh repo view "$github_repo" --json nameWithOwner --jq .nameWithOwner)"
  # Capture the validated github client id for subsequent prototype deployment and prerequisite checks steps.
  github_client_id="$(gh variable get AZURE_CLIENT_ID --repo "$github_repo")"
  # Capture the validated github tenant id for subsequent prototype deployment and prerequisite checks steps.
  github_tenant_id="$(gh variable get AZURE_TENANT_ID --repo "$github_repo")"
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if [[ -z "$github_client_id" || "$github_tenant_id" != "$tenant_id" ]]; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "The repository must have an existing AZURE_CLIENT_ID and an AZURE_TENANT_ID matching the selected Azure tenant." >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Capture the validated github principal id for subsequent prototype deployment and prerequisite checks steps.
  github_principal_id="$(az ad sp show --id "$github_client_id" --query id --output tsv)"
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if [[ -z "$github_principal_id" || "$github_principal_id" == None ]]; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "The GitHub deployment service principal was not found in the selected tenant." >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
fi

# Validate the staff redirect configuration and required MortgageCustomer app role.
# Capture the validated staff app for subsequent prototype deployment and prerequisite checks steps.
staff_app="$(az ad app show --id "$staff_client_id" --output json)"
# Capture the validated staff object id for subsequent prototype deployment and prerequisite checks steps.
staff_object_id="$(jq -er '.id | select(type == "string" and length > 0)' <<< "$staff_app")"
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if ! jq -e '
  ((.web.redirectUris // []) | type == "array" and all(.[]; type == "string")) and
  ((.web.redirectUriSettings // []) | type == "array" and all(.[]; .index == null))
' <<< "$staff_app" >/dev/null; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "The staff registration has invalid or indexed web redirect settings; review it before deployment." >&2
  # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the validated api sp for subsequent prototype deployment and prerequisite checks steps.
api_sp="$(az ad sp show --id "$api_client_id" --output json)"
# Capture the validated api principal id for subsequent prototype deployment and prerequisite checks steps.
api_principal_id="$(jq -er '.id' <<< "$api_sp")"
# Capture the validated customer role id for subsequent prototype deployment and prerequisite checks steps.
customer_role_id="$(jq -er '[.appRoles[] | select(.value == "MortgageCustomer" and .isEnabled and (.allowedMemberTypes | index("Application")))] | if length == 1 then
  .[0].id else error("MortgageCustomer application role missing or ambiguous") end' <<< "$api_sp")"

# Automated deployments must reuse the retained identities and their existing API role grant.
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$automated" == true ]]; then
  # Apply the prototype deployment and prerequisite checks step to every item in the declared set.
  for identity in pull mortgages products customer-sessions bootstrap staff notifications notifications-scaler outbox-publisher; do
    # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
    if ! identity_json="$(az identity show --name "mortgage-demo-env-$identity" --resource-group "$resource_group" --output json)"; then
      # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
      echo "Required retained identity mortgage-demo-env-$identity is unavailable; complete one-time setup before deployment." >&2
      # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
      exit 1
    fi
    # Extract or validate structured deployment state for prototype deployment and prerequisite checks.
    jq -e '.principalId | type == "string" and length > 0' <<< "$identity_json" >/dev/null
    # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
    if [[ "$identity" == customer-sessions ]]; then
      # Capture the validated expected customer principal for subsequent prototype deployment and prerequisite checks steps.
      expected_customer_principal="$(jq -er '.principalId' <<< "$identity_json")"
      # Capture the validated expected customer client for subsequent prototype deployment and prerequisite checks steps.
      expected_customer_client="$(jq -er '.clientId' <<< "$identity_json")"
    fi
  done
  # Capture the validated assignment url for subsequent prototype deployment and prerequisite checks steps.
  assignment_url="https://graph.microsoft.com/v1.0/servicePrincipals/$expected_customer_principal/appRoleAssignments"
  # Capture the validated customer assignments for subsequent prototype deployment and prerequisite checks steps.
  customer_assignments="$(az rest --method get --url "$assignment_url" --output json)"
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if ! jq -e '.value | type == "array"' <<< "$customer_assignments" >/dev/null; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "Microsoft Graph returned an invalid customer app-role assignment list." >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if ! jq -e --arg resource "$api_principal_id" --arg role "$customer_role_id" \
      'any(.value[]; .resourceId == $resource and .appRoleId == $role)' <<< "$customer_assignments" >/dev/null; then
    # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
    if jq -e '."@odata.nextLink" != null' <<< "$customer_assignments" >/dev/null; then
      # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
      echo "Customer app-role results are paginated; verify the MortgageCustomer assignment before deployment." >&2
      # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
      exit 1
    fi
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "The retained customer identity lacks its MortgageCustomer app role; complete one-time setup before deployment." >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
fi

# Refuse known legacy notification layouts before deploying over an existing group.
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$group_exists" == true ]]; then
  # Capture the validated existing apps for subsequent prototype deployment and prerequisite checks steps.
  existing_apps="$(az containerapp list --resource-group "$resource_group" --output json)"
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if ! jq -e 'type == "array"' <<< "$existing_apps" >/dev/null; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "Could not verify existing Container Apps; refusing deployment." >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Capture the validated existing jobs for subsequent prototype deployment and prerequisite checks steps.
  existing_jobs="$(az containerapp job list --resource-group "$resource_group" --output json)"
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if ! jq -e 'type == "array"' <<< "$existing_jobs" >/dev/null; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "Could not verify existing Container Apps Jobs; refusing deployment." >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if jq -e 'any(.[]; .name == "mortgage-demo-env-outbox-publisher")' <<< "$existing_jobs" >/dev/null; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "A legacy scheduled publisher job exists. Use the reviewed deployment workflow to migrate it safely." >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if jq -e 'any(.[]; .name == "mortgage-api")' <<< "$existing_apps" >/dev/null &&
     # Perform the next required step in prototype deployment and prerequisite checks.
     ! jq -e 'any(.[]; .name == "mortgage-api" and
       any(.properties.template.containers[0].env[]?; .name == "Notifications__WorkerModel" and .value == "separate")) and
       any(.[]; .name == "notifications-worker")' <<< "$existing_apps" >/dev/null; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "An older notification publisher is still hosted in mortgage-api. Deployment stopped before making changes." >&2
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "Complete one-time setup and reconcile the API and continuous publisher before relying on notifications." >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
fi

# Show the exact target and overwrite/cost risks before an interactive deployment proceeds.
# Provide the operator with status or guidance for prototype deployment and prerequisite checks.
echo "Resource group: $resource_group ($location; exists: $group_exists)"
# Provide the operator with status or guidance for prototype deployment and prerequisite checks.
echo "Registry: $registry; SQL server: $sql_server; storage: $storage"
# Provide the operator with status or guidance for prototype deployment and prerequisite checks.
echo "Staff app registration $staff_client_id will receive the deployed sign-in and sign-out callback URIs."
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$configure_github" == true ]]; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "GitHub repository: https://github.com/$github_repo; existing deployment client: $github_client_id"
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "Its Contributor role will be granted on the resource group, and constrained role-assignment access on the notification queue."
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "Repository subscription, resource-group and registry variables will be updated after deployment."
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
elif [[ "$automated" != true ]]; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "GitHub deployment permissions and variables must be configured manually."
fi
# Provide the operator with status or guidance for prototype deployment and prerequisite checks.
echo "Existing resources and app settings may be overwritten. Do not run this alongside a GitHub deployment."
# Provide the operator with status or guidance for prototype deployment and prerequisite checks.
echo "The deployment principal needs deployment and role-assignment permissions and Entra app-management permissions."
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$automated" != true && -z "$setup_config" ]]; then
  # Collect the operator input required to continue prototype deployment and prerequisite checks.
  read -r -p "Create or update these Azure resources? Type yes to continue: " confirm
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if [[ "$confirm" != "yes" ]]; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "Deployment cancelled."
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
fi

# Remove the private parameter file on success or failure and surface partial deployment risk.
# Define a reusable operation for prototype deployment and prerequisite checks.
cleanup() {
  # Capture the exit status of the operation being handled for subsequent prototype deployment and prerequisite checks steps.
  local status=$?
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if [[ -n "${parameter_file:-}" ]]; then
    # Complete this separate operation before continuing the workflow.
    rm -f -- "$parameter_file"; fi
  if [[ -n "${deploy_error_file:-}" ]]; then
    rm -f -- "$deploy_error_file"
  fi
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if [[ "$status" != 0 ]]; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "Quickstart failed. Partial resources or configuration may remain and incur charges; correct the error and retry with the same names and secrets." >&2
  fi
}
# Coordinate a required shell operation in prototype deployment and prerequisite checks.
trap cleanup EXIT

# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$group_exists" == false ]]; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "Creating resource group..."
  # Apply or configure the Azure state needed for prototype deployment and prerequisite checks.
  az group create --name "$resource_group" --location "$location" --output none
fi

# Reserve the selected mode before deploying any app. Preserve other group tags.
AZURE_SUBSCRIPTION_ID="$subscription_id" AZURE_RESOURCE_GROUP="$resource_group" mode_initialize

# Keep generated deployment parameters private because they contain application secrets.
# Capture the validated parameter file for subsequent prototype deployment and prerequisite checks steps.
parameter_file="$(mktemp "${TMPDIR:-/tmp}/mortgage-parameters.XXXXXXXX")"
# Manage local files required by prototype deployment and prerequisite checks.
chmod 600 "$parameter_file"

# Prepare scoped state needed by prototype deployment and prerequisite checks.
export location registry sql_server storage api_client_id staff_client_id staff_secret principal_id principal_type products_key eligibility_key operator_health_key
# Extract or validate structured deployment state for prototype deployment and prerequisite checks.
jq -n '{
  "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
  contentVersion: "1.0.0.0",
  parameters: ({
    location: {value: env.location},
    containerRegistryName: {value: env.registry},
    containerAppEnvironmentName: {value: "cae-pd-mortgage-prototype"},
    sqlServerName: {value: env.sql_server},
    documentStorageAccountName: {value: env.storage},
    mortgagesWebAppName: {value: "ca-pd-mortgage-customer-web"},
    staffWebAppName: {value: "ca-pd-mortgage-staff-web"},
    mortgageApiAppName: {value: "ca-pd-mortgage-api"},
    productsApiAppName: {value: "ca-pd-mortgage-products-api"},
    eligibilityApiAppName: {value: "ca-pd-mortgage-eligibility-api"},
    mortgageApiClientId: {value: env.api_client_id},
    staffClientId: {value: env.staff_client_id},
    staffClientSecret: {value: env.staff_secret},
    customerIdentityTenantId: {value: (env.CUSTOMER_IDENTITY_TENANT_ID // "")},
    demoCustomerObjectId: {value: (env.PROTOTYPE_DEMO_CUSTOMER_OBJECT_ID // "")},
    customerIdentityClientId: {value: (env.CUSTOMER_IDENTITY_CLIENT_ID // "")},
    customerIdentityInstance: {value: (env.CUSTOMER_IDENTITY_INSTANCE // "")},
    customerIdentityClientSecret: {value: (env.CUSTOMER_IDENTITY_CLIENT_SECRET // "")},
    pipelinePrincipalId: {value: env.principal_id},
    pipelinePrincipalType: {value: env.principal_type},
    productServiceApiKey: {value: env.products_key},
    eligibilityServiceApiKey: {value: env.eligibility_key},
    operatorHealthKey: {value: env.operator_health_key},
    notificationsMode: {value: env.NOTIFICATIONS_MODE},
    resendKeyVaultSecretUri: {value: env.RESEND_VAULT_SECRET_URI},
    resendFrom: {value: env.RESEND_FROM},
    resendRecipient: {value: env.RESEND_RECIPIENT},
    resendDailyLimit: {value: (env.RESEND_DAILY_LIMIT | tonumber)},
    imageTag: {value: "latest"},
    deploymentMode: {value: env.DEPLOYMENT_MODE}
  } + (if (env.AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT // "") != "" then
    {documentAnalysisName:{value:env.AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT}} else {} end)
    + (if (env.AZURE_TRAINING_STORAGE_ACCOUNT // "") != "" then
    {documentTrainingStorageName:{value:env.AZURE_TRAINING_STORAGE_ACCOUNT}} else {} end)
    + (if (env.AZURE_SERVICE_BUS_NAMESPACE // "") != "" then
    {serviceBusNamespaceName:{value:env.AZURE_SERVICE_BUS_NAMESPACE}} else {} end))
}' > "$parameter_file"
# Perform the next required step in prototype deployment and prerequisite checks.
unset staff_secret products_key eligibility_key operator_health_key RESEND_RECIPIENT

# Run one deployment phase; the arguments control the deployment name, app
# creation, bootstrap-job creation, and whether a new SQL server is created.
# Define a reusable operation for prototype deployment and prerequisite checks.
deploy() {
  local attempt status document_analysis_name
  document_analysis_name="$(jq -er '.parameters.documentAnalysisName.value // (.parameters.documentStorageAccountName.value + "-ai")' "$parameter_file")"
  deploy_error_file="$(mktemp "${TMPDIR:-/tmp}/mortgage-deployment-error.XXXXXXXX")"
  for attempt in 1 2 3 4; do
    if az deployment group create --name "$1" --resource-group "$resource_group" \
      --template-file infra/main.bicep --parameters "@$parameter_file" \
      --parameters "deployApps=$2" "deployBootstrap=$3" "createSqlServer=$4" --output none \
      2>"$deploy_error_file"; then
      cat "$deploy_error_file" >&2
      rm -f -- "$deploy_error_file"
      deploy_error_file=''
      return 0
    else
      status=$?
    fi
    cat "$deploy_error_file" >&2
    if [[ "$4" == false && "$attempt" -lt 4 ]] &&
      sed -n '/^ERROR: /,$p' "$deploy_error_file" | sed '1s/^ERROR: //' | jq -se '
        def only_sql_conflicts:
          if type != "object" then false
          elif .code == "ConflictingDatabaseOperation" then
            ((.details // []) | type == "array" and length == 0)
          elif (.code == "DeploymentFailed" or .code == "ResourceDeploymentFailure") then
            (.details | type == "array" and length > 0 and all(.[]; only_sql_conflicts))
          else false end;
        length == 1 and (.[0].error |
          only_sql_conflicts and
          all(.. | objects | select(has("code"));
            .code == "ConflictingDatabaseOperation" or
            .code == "DeploymentFailed" or .code == "ResourceDeploymentFailure"))
      ' >/dev/null 2>&1; then
      echo "SQL database operations are still in progress; retrying $1 in $((attempt * 60)) seconds (attempt $((attempt + 1)) of 4)." >&2
      sleep "$((attempt * 60))"
    elif [[ "$4" == false && "$attempt" -lt 4 ]] &&
      sed -n '/^ERROR: /,$p' "$deploy_error_file" | sed '1s/^ERROR: //' | jq -se \
        --arg account "/subscriptions/$subscription_id/resourceGroups/$resource_group/providers/Microsoft.CognitiveServices/accounts/$document_analysis_name" '
        def only_account_update_error:
          if type != "object" then false
          elif .code == "InternalServerError" then ((.details // []) | type == "array" and length == 0)
          elif .code == "OperationError" then
            .message == "Failed to Update the resource. Provisioning state: failed" and
            (.details | type == "array" and length == 1 and all(.[]; only_account_update_error))
          elif .code == "DeploymentFailed" or .code == "ResourceDeploymentFailure" then
            (.details | type == "array" and length == 1 and all(.[]; only_account_update_error))
          else false end;
        length == 1 and (.[0].error |
          only_account_update_error and
          ([.. | objects | select(.code == "ResourceDeploymentFailure" and
            ((.target // "") | ascii_downcase) == ($account | ascii_downcase))] | length == 1) and
          ([.. | objects | select(.code == "OperationError")] | length == 1) and
          ([.. | objects | select(.code == "InternalServerError")] | length == 1) and
          all(.. | objects | select(has("code"));
            .code == "DeploymentFailed" or .code == "ResourceDeploymentFailure" or
            .code == "OperationError" or .code == "InternalServerError"))
      ' >/dev/null 2>&1; then
      echo "Document Intelligence returned an internal error while updating; retrying $1 in $((attempt * 60)) seconds (attempt $((attempt + 1)) of 4)." >&2
      sleep "$((attempt * 60))"
    else
      rm -f -- "$deploy_error_file"
      deploy_error_file=''
      return "$status"
    fi
  done
}

deployment_foundation() {
# Reuse the requested SQL server rather than attempting to create a duplicate.
# Capture the validated servers for subsequent prototype deployment and prerequisite checks steps.
servers="$(az sql server list --resource-group "$resource_group" --output json)"
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if jq -e --arg name "$sql_server" 'any(.[]; .name == $name)' <<< "$servers" >/dev/null; then
  # Capture the validated create sql server for subsequent prototype deployment and prerequisite checks steps.
  create_sql_server=false
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "Reusing existing SQL server: $sql_server"
# Handle the fallback path when the preceding prerequisite did not pass.
else
  # Capture the validated create sql server for subsequent prototype deployment and prerequisite checks steps.
  create_sql_server=true
fi

# Deploy shared networking, private services and identities before app-specific resources.
# Provide the operator with status or guidance for prototype deployment and prerequisite checks.
echo "Deploying foundation..."
# Perform the next required step in prototype deployment and prerequisite checks.
deploy mortgage-foundation false false "$create_sql_server"
if [[ "$automated" == true ]]; then
  echo "Preparing the fictional document classifier..."
  python3 infra/document-analysis/train-classifier.py
else
  echo "Document classifier training runs in the prototype creation or deploy-changes workflow after deployment permissions are configured."
fi
# Capture the validated customer principal for subsequent prototype deployment and prerequisite checks steps.
customer_principal="$(az deployment group show --name mortgage-foundation --resource-group "$resource_group" \
  --query properties.outputs.customerSessionsIdentityPrincipalId.value --output tsv)"
# Capture the validated customer client for subsequent prototype deployment and prerequisite checks steps.
customer_client="$(az deployment group show --name mortgage-foundation --resource-group "$resource_group" \
  --query properties.outputs.customerSessionsIdentityClientId.value --output tsv)"
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ -z "$customer_principal" || "$customer_principal" == "None" || -z "$customer_client" || "$customer_client" == "None" ]]; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "Foundation deployment did not return the customer managed identity." >&2
  # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
  exit 1
fi
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$automated" == true && ( "$customer_principal" != "$expected_customer_principal" || "$customer_client" != "$expected_customer_client" ) ]]; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "The customer managed identity changed during deployment; refusing to continue." >&2
  # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
  exit 1
fi

# Remove the API's previous queue receiver grant before setting up the separate publisher.
# Capture the validated mortgage principal for subsequent prototype deployment and prerequisite checks steps.
mortgage_principal="$(az deployment group show --name mortgage-foundation --resource-group "$resource_group" \
  --query properties.outputs.mortgagesIdentityPrincipalId.value --output tsv)"
# Capture the validated queue id for subsequent prototype deployment and prerequisite checks steps.
queue_id="$(az deployment group show --name mortgage-foundation --resource-group "$resource_group" \
  --query properties.outputs.notificationQueueId.value --output tsv)"
# Perform the next required step in prototype deployment and prerequisite checks.
bash infra/deployment/remove-legacy-receiver.sh "$mortgage_principal" "$queue_id"

# Configure only the intended group and queue permissions for the existing GitHub identity.
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$configure_github" == true ]]; then
  # Capture the validated publisher principal for subsequent prototype deployment and prerequisite checks steps.
  publisher_principal="$(az deployment group show --name mortgage-foundation --resource-group "$resource_group" \
    --query properties.outputs.outboxPublisherIdentityPrincipalId.value --output tsv)"
  # Capture the validated worker principal for subsequent prototype deployment and prerequisite checks steps.
  worker_principal="$(az deployment group show --name mortgage-foundation --resource-group "$resource_group" \
    --query properties.outputs.notificationsIdentityPrincipalId.value --output tsv)"
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if [[ ! "$mortgage_principal" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]] ||
    # Perform the next required step in prototype deployment and prerequisite checks.
    [[ ! "$publisher_principal" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]] ||
    # Perform the next required step in prototype deployment and prerequisite checks.
    [[ ! "$worker_principal" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]] ||
    # Perform the next required step in prototype deployment and prerequisite checks.
    ! jq -en --arg queue "$queue_id" --arg prefix "/subscriptions/$subscription_id/resourceGroups/$resource_group/providers/Microsoft.ServiceBus/namespaces/" \
      '($queue | ascii_downcase) as $q | ($q | startswith($prefix | ascii_downcase)) and ($q | endswith("/queues/queue-submission-notifications"))' >/dev/null; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "Foundation deployment did not return the expected notification identities and queue." >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Capture the validated group scope for subsequent prototype deployment and prerequisite checks steps.
  group_scope="/subscriptions/$subscription_id/resourceGroups/$resource_group"
  # Capture the validated assignments for subsequent prototype deployment and prerequisite checks steps.
  assignments="$(az role assignment list --assignee "$github_principal_id" --scope "$group_scope" --output json)"
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if ! jq -e --arg scope "$group_scope" 'any(.[]; (.scope | ascii_downcase) == ($scope | ascii_downcase) and .roleDefinitionName == "Contributor" and (.condition == null or .condition == ""))' <<< "$assignments" >/dev/null; then
    # Apply or configure the Azure state needed for prototype deployment and prerequisite checks.
    az role assignment create --assignee-object-id "$github_principal_id" --assignee-principal-type ServicePrincipal \
      --role Contributor --scope "$group_scope" --output none
  fi
  # Capture the validated sender for subsequent prototype deployment and prerequisite checks steps.
  sender=69a216fc-b8fb-44d8-bc22-1f3c2cd27a39
  # Capture the validated receiver for subsequent prototype deployment and prerequisite checks steps.
  receiver=4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0
  # Capture the validated admin role for subsequent prototype deployment and prerequisite checks steps.
  admin_role=f58310d9-a9f6-439a-9e8d-f62e7b41a168
  # Capture the validated condition for subsequent prototype deployment and prerequisite checks steps.
  condition="((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR ((@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$sender} AND @Request[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$publisher_principal}) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$receiver} AND @Request[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$worker_principal}))) AND ((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR ((@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$sender} AND @Resource[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$publisher_principal}) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$receiver} AND @Resource[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$worker_principal})))"
  # Capture the validated queue assignments for subsequent prototype deployment and prerequisite checks steps.
  queue_assignments="$(az role assignment list --assignee "$github_principal_id" --scope "$queue_id" --output json)"
  # Capture the validated matching admin for subsequent prototype deployment and prerequisite checks steps.
  matching_admin="$(jq --arg scope "$queue_id" --arg role "$admin_role" \
    '[.[] | select((.scope | ascii_downcase) == ($scope | ascii_downcase) and (.roleDefinitionId | ascii_downcase | endswith("/" + $role)))]' <<< "$queue_assignments")"
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if [[ "$(jq 'length' <<< "$matching_admin")" == 0 ]]; then
    # Apply or configure the Azure state needed for prototype deployment and prerequisite checks.
    az role assignment create --assignee-object-id "$github_principal_id" --assignee-principal-type ServicePrincipal \
      --role "$admin_role" --scope "$queue_id" --condition "$condition" --condition-version 2.0 --output none
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  elif ! jq -e --arg condition "$condition" 'any(.[];
    (.condition // "" | gsub("\\s"; "") | ascii_downcase) == ($condition | gsub("\\s"; "") | ascii_downcase) and
    .conditionVersion == "2.0")' <<< "$matching_admin" >/dev/null; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "An existing queue-scoped RBAC administrator assignment has a different condition. It was not changed; review it before retrying." >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if [[ "$(jq 'length' <<< "$matching_admin")" -gt 1 ]]; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "Multiple queue-scoped RBAC administrator assignments exist; review other assignments for broader permissions." >&2
  fi
fi

# Grant the retained customer identity its API app role during interactive first-time setup.
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$automated" != true ]]; then
  # Capture the validated identity available for subsequent prototype deployment and prerequisite checks steps.
  identity_available=false
  # Apply the prototype deployment and prerequisite checks step to every item in the declared set.
  for ((attempt=1; attempt<=12; attempt++)); do
    # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
    if az ad sp show --id "$customer_client" --output none; then
      # Capture the validated identity available for subsequent prototype deployment and prerequisite checks steps.
      identity_available=true
      # Perform the next required step in prototype deployment and prerequisite checks.
      break
    fi
    # Coordinate a required shell operation in prototype deployment and prerequisite checks.
    sleep 10
  done
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if [[ "$identity_available" != true ]]; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "The customer managed identity is not available in Entra. Verify directory permissions before retrying." >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi

  # Capture the validated assignment url for subsequent prototype deployment and prerequisite checks steps.
  assignment_url="https://graph.microsoft.com/v1.0/servicePrincipals/$customer_principal/appRoleAssignments"
  # Capture the validated existing assignment for subsequent prototype deployment and prerequisite checks steps.
  existing_assignment="$(az rest --method get --url "$assignment_url" --output json |
    # Extract or validate structured deployment state for prototype deployment and prerequisite checks.
    jq -r --arg resource "$api_principal_id" --arg role "$customer_role_id" \
      '[.value[] | select(.resourceId == $resource and .appRoleId == $role)] | length')"
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if [[ "$existing_assignment" == "0" ]]; then
    # Capture the validated assignment body for subsequent prototype deployment and prerequisite checks steps.
    assignment_body="$(jq -n --arg principal "$customer_principal" --arg resource "$api_principal_id" \
      --arg role "$customer_role_id" '{principalId:$principal,resourceId:$resource,appRoleId:$role}')"
    # Apply or configure the Azure state needed for prototype deployment and prerequisite checks.
    az rest --method post --url "$assignment_url" --body "$assignment_body" --output none
  fi
fi

}

deployment_prepare_images() {
# Build every prototype image in ACR so the deployment host needs no local Docker daemon.
# Provide the operator with status or guidance for prototype deployment and prerequisite checks.
echo "Building images in Azure Container Registry..."
}

deployment_verify_images() {
  if [[ "${CREATE_IMMUTABLE_IMAGES:-false}" != true ]]; then
    return
  fi
  local registry_server service repository digest refs updated_parameters
  registry_server="$(az acr show --name "$registry" --resource-group "$resource_group" --query loginServer --output tsv)"
  if [[ ! "$registry_server" =~ ^[A-Za-z0-9][A-Za-z0-9.-]+$ ]] ||
     ! jq -e --arg sha "$GITHUB_SHA" --arg registry "$registry" \
       '.commit == $sha and .registry == $registry and (.images | type == "object" and length == 8)' "$RELEASE_MANIFEST" >/dev/null; then
    echo "The creation image manifest is invalid." >&2
    return 1
  fi
  refs='{}'
  for service in "${job_services[@]}" "${app_services[@]}"; do
    repository="$(service_image "$service")"
    digest="$(jq -er --arg service "$service" --arg repository "$repository" \
      '.images[$service] | select(.repository == $repository) | .digest | select(test("^sha256:[0-9a-f]{64}$"))' "$RELEASE_MANIFEST")"
    refs="$(jq -cn --argjson refs "$refs" --arg service "$service" \
      --arg image "$registry_server/$repository@$digest" '$refs + {($service):$image}')"
  done
  updated_parameters="$(jq -ce --argjson refs "$refs" '.parameters.imageRefs = {value:$refs}' "$parameter_file")"
  printf '%s\n' "$updated_parameters" > "$parameter_file"
}

deployment_bootstrap() {
# Apply and wait for the private schema bootstrap before deploying dependent applications.
# Provide the operator with status or guidance for prototype deployment and prerequisite checks.
echo "Deploying the private database bootstrap job..."
# Perform the next required step in prototype deployment and prerequisite checks.
deploy mortgage-bootstrap false true false
# Capture the validated job name for subsequent prototype deployment and prerequisite checks steps.
job_name="$(az deployment group show --name mortgage-bootstrap --resource-group "$resource_group" \
  --query properties.outputs.databaseBootstrapJobName.value --output tsv)"
run_bootstrap_job "$job_name" "$resource_group"

}

deployment_apps() {
# Preserve existing bindings when redeploying the public apps.
source infra/deployment/custom-domain-bindings.sh
existing_web_apps="$(az containerapp list --resource-group "$resource_group" --output json)"
if ! jq -e 'type == "array"' <<< "$existing_web_apps" >/dev/null; then
  echo "Could not verify existing web apps; refusing deployment." >&2
  exit 1
fi
for web_app in ca-pd-mortgage-staff-web ca-pd-mortgage-customer-web; do
  count="$(jq -er --arg name "$web_app" '[.[] | select(.name == $name)] | length' <<< "$existing_web_apps")"
  domains='[]'
  if [[ "$count" == 1 ]]; then
    current_app="$(az containerapp show --resource-group "$resource_group" --name "$web_app" --output json)"
    domains="$(custom_domain_bindings <<< "$current_app")"
  elif [[ "$count" != 0 ]]; then
    echo "Duplicate web apps named $web_app; refusing deployment." >&2
    exit 1
  fi
  if [[ "$web_app" == ca-pd-mortgage-staff-web ]]; then param=staffCustomDomains; else param=customerCustomDomains; fi
  updated_parameters="$(jq -ce --arg param "$param" --argjson domains "$domains" \
    '.parameters[$param] = {value: $domains}' "$parameter_file")"
  printf '%s\n' "$updated_parameters" > "$parameter_file"
done

# Deploy the public web apps and private APIs after successful database bootstrap.
# Provide the operator with status or guidance for prototype deployment and prerequisite checks.
echo "Deploying applications..."
# Perform the next required step in prototype deployment and prerequisite checks.
deploy mortgage-apps true true false
# Capture the validated customer url for subsequent prototype deployment and prerequisite checks steps.
customer_url="$(az deployment group show --name mortgage-apps --resource-group "$resource_group" \
  --query properties.outputs.mortgagesWebUrl.value --output tsv)"
# Capture the validated staff url for subsequent prototype deployment and prerequisite checks steps.
staff_url="$(az deployment group show --name mortgage-apps --resource-group "$resource_group" \
  --query properties.outputs.staffWebUrl.value --output tsv)"

}

deployment_finish() {
# Register the deployed staff app callback URLs without removing existing redirect URIs.
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$staff_url" != https://* ]]; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "Deployment did not return an HTTPS staff URL." >&2
  # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
  exit 1
fi
# Fetch again immediately before updating so redirects added during deployment are retained.
# Capture the validated staff app for subsequent prototype deployment and prerequisite checks steps.
staff_app="$(az ad app show --id "$staff_client_id" --output json)"
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if ! jq -e --arg id "$staff_object_id" '.id == $id' <<< "$staff_app" >/dev/null; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "The staff registration changed during deployment; refusing to update callbacks." >&2
  # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the validated staff update for subsequent prototype deployment and prerequisite checks steps.
staff_update="$(jq -ce --arg signin "$staff_url/signin-oidc" --arg signout "$staff_url/signout-callback-oidc" \
  '(.web.redirectUris // []) as $uris | if ($uris | type == "array" and all(.[]; type == "string")) and
     ((.web.redirectUriSettings // []) | type == "array" and all(.[]; .index == null)) then
    {web: (((.web // {}) | del(.redirectUriSettings)) + {redirectUris:($uris + [$signin, $signout] | unique)})}
   else error("Invalid staff redirect URI list") end' <<< "$staff_app")"
if ! jq -e --arg signin "$staff_url/signin-oidc" --arg signout "$staff_url/signout-callback-oidc" \
  '(.web.redirectUris // []) as $uris | ($uris | index($signin)) != null and ($uris | index($signout)) != null' <<< "$staff_app" >/dev/null; then
  # Apply or configure the Azure state needed for prototype deployment and prerequisite checks.
  az rest --method patch --url "https://graph.microsoft.com/v1.0/applications/$staff_object_id" \
    --body "$staff_update" --output none
  # Capture the validated callbacks verified for subsequent prototype deployment and prerequisite checks steps.
  callbacks_verified=false
  # Apply the prototype deployment and prerequisite checks step to every item in the declared set.
  for ((attempt=1; attempt<=6; attempt++)); do
    # Capture the validated staff after for subsequent prototype deployment and prerequisite checks steps.
    staff_after="$(az ad app show --id "$staff_client_id" --output json)"
    # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
    if jq -e --argjson before "$staff_app" --arg signin "$staff_url/signin-oidc" --arg signout "$staff_url/signout-callback-oidc" '
      .web as $web | (.web.redirectUris // []) as $uris |
      ($uris | index($signin)) != null and ($uris | index($signout)) != null and
      all(($before.web.redirectUris // [])[]; . as $old | ($uris | index($old)) != null) and
      all((($before.web // {}) | to_entries[] | select(.key != "redirectUris" and .key != "redirectUriSettings")); . as $entry | $web[$entry.key] == $entry.value)
    ' <<< "$staff_after" >/dev/null; then
      # Capture the validated callbacks verified for subsequent prototype deployment and prerequisite checks steps.
      callbacks_verified=true
      # Perform the next required step in prototype deployment and prerequisite checks.
      break
    fi
    # Coordinate a required shell operation in prototype deployment and prerequisite checks.
    sleep 5
  done
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if [[ "$callbacks_verified" != true ]]; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "Staff callbacks and web settings could not be verified; inspect the registration and restore any missing settings before retrying." >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
fi

# Apply the prototype deployment and prerequisite checks step to every item in the declared set.
for url in "$customer_url" "$staff_url"; do
  # Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
  if [[ "$url" != https://* ]]; then
    # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
    echo "Deployment did not return an HTTPS application URL." >&2
    # Stop prototype deployment and prerequisite checks when the current validation or operation cannot safely continue.
    exit 1
  fi
  wait_for_web_readiness "$url"
done

# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$configure_github" == true ]]; then
  # Apply or configure the GitHub state needed for prototype deployment and prerequisite checks.
  gh variable set AZURE_SUBSCRIPTION_ID --repo "$github_repo" --body "$subscription_id"
  # Apply or configure the GitHub state needed for prototype deployment and prerequisite checks.
  gh variable set AZURE_RESOURCE_GROUP --repo "$github_repo" --body "$resource_group"
  # Apply or configure the GitHub state needed for prototype deployment and prerequisite checks.
  gh variable set AZURE_CONTAINER_REGISTRY --repo "$github_repo" --body "$registry"
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "GitHub repository variables updated. Allow time for Azure role assignments to propagate."
fi
# Provide the operator with status or guidance for prototype deployment and prerequisite checks.
echo "Customer app: $customer_url"
# Provide the operator with status or guidance for prototype deployment and prerequisite checks.
echo "Staff app: $staff_url"
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$automated" != true && "$configure_github" != true ]]; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  echo "Configure GitHub deployment permissions and variables manually before running the workflow."
fi
# Provide the operator with status or guidance for prototype deployment and prerequisite checks.
echo "Readiness checks do not test sign-in, document uploads or a complete submission."
# Provide the operator with status or guidance for prototype deployment and prerequisite checks.
echo "Resources remain billable. Review Azure Cost Management and delete the resource group when finished."
# Gate prototype deployment and prerequisite checks on the prerequisite expressed in this condition.
if [[ "$automated" == true && -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  # Provide the operator with status or guidance for prototype deployment and prerequisite checks.
  printf '## Prototype deployed\n\n- Customer: %s\n- Staff: %s\n\nResources remain billable until removed.\n' \
    "$customer_url" "$staff_url" >> "$GITHUB_STEP_SUMMARY"
fi
}

run_deployment_pipeline create "$registry"
