#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail

# Recreate or reconcile a dedicated prototype group after deletion or partial setup.
# Reuses GitHub-stored identifiers and administrator-supplied secrets; never creates new app registrations.
# Perform the next required step in prototype recovery workflow.
cd "$(dirname "$0")/.."

# Check command-line clients before querying either Azure or GitHub.
# Apply the prototype recovery workflow step to every item in the declared set.
for command in az gh jq openssl; do
  # Verify that each required command-line tool is installed before continuing.
  if ! command -v "$command" >/dev/null 2>&1; then
    # Provide the operator with status or guidance for prototype recovery workflow.
    echo "Missing required command: $command" >&2
    # Stop prototype recovery workflow when the current validation or operation cannot safely continue.
    exit 1
  fi
done

# Recovery is run by an administrator, not by the GitHub deployment identity.
# Gate prototype recovery workflow on the prerequisite expressed in this condition.
if ! az account show --output none; then
  # Provide the operator with status or guidance for prototype recovery workflow.
  echo "Sign in as an Azure administrator and select the target subscription first." >&2
  # Stop prototype recovery workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Gate prototype recovery workflow on the prerequisite expressed in this condition.
if ! gh auth status --hostname github.com >/dev/null; then
  # Provide the operator with status or guidance for prototype recovery workflow.
  echo "Sign in to GitHub CLI with permission to manage this repository's variables and secrets." >&2
  # Stop prototype recovery workflow when the current validation or operation cannot safely continue.
  exit 1
fi

# Capture the validated subscription for subsequent prototype recovery workflow steps.
subscription="$(az account show --query id --output tsv)"
# Capture the validated tenant for subsequent prototype recovery workflow steps.
tenant="$(az account show --query tenantId --output tsv)"
# Provide the operator with status or guidance for prototype recovery workflow.
echo "Selected subscription: $subscription"
# Provide the operator with status or guidance for prototype recovery workflow.
echo "Selected tenant: $tenant"
# Collect the operator input required to continue prototype recovery workflow.
read -r -p "GitHub repository (owner/name): " github_repo
# Gate prototype recovery workflow on the prerequisite expressed in this condition.
if [[ ! "$github_repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
  # Provide the operator with status or guidance for prototype recovery workflow.
  echo "Enter a GitHub repository as owner/name." >&2
  # Stop prototype recovery workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the GitHub repository that will receive deployment configuration for subsequent prototype recovery workflow steps.
github_repo="$(gh repo view "$github_repo" --json nameWithOwner --jq .nameWithOwner)"

# Reuse the app registrations retained outside the deleted resource group.
# Capture the validated github client id for subsequent prototype recovery workflow steps.
github_client_id="$(gh variable get AZURE_CLIENT_ID --repo "$github_repo")"
# Capture the validated github tenant id for subsequent prototype recovery workflow steps.
github_tenant_id="$(gh variable get AZURE_TENANT_ID --repo "$github_repo")"
# Capture the validated api client id for subsequent prototype recovery workflow steps.
api_client_id="$(gh variable get MORTGAGE_API_CLIENT_ID --repo "$github_repo")"
# Capture the validated staff client id for subsequent prototype recovery workflow steps.
staff_client_id="$(gh variable get STAFF_CLIENT_ID --repo "$github_repo")"
# Gate prototype recovery workflow on the prerequisite expressed in this condition.
if [[ -z "$github_client_id" || "$github_tenant_id" != "$tenant" ]]; then
  # Provide the operator with status or guidance for prototype recovery workflow.
  echo "The repository's deployment app must already exist and its tenant must match the selected Azure tenant." >&2
  # Stop prototype recovery workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Gate prototype recovery workflow on the prerequisite expressed in this condition.
if [[ -z "$api_client_id" || -z "$staff_client_id" ]]; then
  # Provide the operator with status or guidance for prototype recovery workflow.
  echo "The repository must already contain MORTGAGE_API_CLIENT_ID and STAFF_CLIENT_ID variables." >&2
  # Stop prototype recovery workflow when the current validation or operation cannot safely continue.
  exit 1
fi

# Reuse resource names retained in repository variables to avoid accidental name changes.
# Capture the Azure Container Registry login server for image validation for subsequent prototype recovery workflow steps.
registry="$(gh variable get AZURE_CONTAINER_REGISTRY --repo "$github_repo")"
# Capture the validated sql server for subsequent prototype recovery workflow steps.
sql_server="$(gh variable get AZURE_SQL_SERVER --repo "$github_repo")"
# Capture the validated storage for subsequent prototype recovery workflow steps.
storage="$(gh variable get AZURE_STORAGE_ACCOUNT --repo "$github_repo")"
# Gate prototype recovery workflow on the prerequisite expressed in this condition.
if [[ -z "$registry" || -z "$sql_server" || -z "$storage" ]]; then
  # Provide the operator with status or guidance for prototype recovery workflow.
  echo "The repository must retain AZURE_CONTAINER_REGISTRY, AZURE_SQL_SERVER and AZURE_STORAGE_ACCOUNT variables." >&2
  # Stop prototype recovery workflow when the current validation or operation cannot safely continue.
  exit 1
fi

# Reuse the saved group location when retrying after a partially completed deployment.
# Collect the operator input required to continue prototype recovery workflow.
read -r -p "Name of the prototype resource group (deleted or partial): " resource_group
# Gate prototype recovery workflow on the prerequisite expressed in this condition.
if [[ ! "$resource_group" =~ ^[A-Za-z0-9._\(\)-]{1,90}$ ]]; then
  # Provide the operator with status or guidance for prototype recovery workflow.
  echo "The resource group name contains unsupported characters." >&2
  # Stop prototype recovery workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the validated group exists for subsequent prototype recovery workflow steps.
group_exists="$(az group exists --name "$resource_group" --output tsv)"
case "$group_exists" in
  # Handle this input or result as a distinct branch of the workflow.
  false)
    # Collect the operator input required to continue prototype recovery workflow.
    read -r -p "Region for the recreated resource group [uksouth]: " location
    # Capture the Azure region selected for the deployment for subsequent prototype recovery workflow steps.
    location="${location:-uksouth}"
    ;;
  # Handle this input or result as a distinct branch of the workflow.
  true)
    # Capture the Azure region selected for the deployment for subsequent prototype recovery workflow steps.
    location="$(az group show --name "$resource_group" --query location --output tsv)"
    # Provide the operator with status or guidance for prototype recovery workflow.
    echo "The resource group already exists in $location; this supports retrying a partially completed setup."
    # Provide the operator with status or guidance for prototype recovery workflow.
    echo "Continue only if this is the dedicated prototype group and its resources may be reconciled."
    # Collect the operator input required to continue prototype recovery workflow.
    read -r -p "Confirm this is the prototype group? Type yes: " group_confirm
    # Gate prototype recovery workflow on the prerequisite expressed in this condition.
    if [[ "$group_confirm" != yes ]]; then
      # Provide the operator with status or guidance for prototype recovery workflow.
      echo "Recovery cancelled."
      # Stop prototype recovery workflow when the current validation or operation cannot safely continue.
      exit 1
    fi
    ;;
  # Handle this input or result as a distinct branch of the workflow.
  *)
    # Provide the operator with status or guidance for prototype recovery workflow.
    echo "Could not determine whether the resource group exists." >&2
    # Stop prototype recovery workflow when the current validation or operation cannot safely continue.
    exit 1
    ;;
esac

# Hidden prompts are used because GitHub cannot reveal existing secret values.
# Collect the operator input required to continue prototype recovery workflow.
read -r -s -p "Existing Staff Web client secret value: " staff_secret
# Provide the operator with status or guidance for prototype recovery workflow.
echo
# Collect the operator input required to continue prototype recovery workflow.
read -r -s -p "Existing Products API key: " products_key
# Provide the operator with status or guidance for prototype recovery workflow.
echo
# Collect the operator input required to continue prototype recovery workflow.
read -r -s -p "Existing Eligibility API key: " eligibility_key
# Provide the operator with status or guidance for prototype recovery workflow.
echo
# Collect the operator input required to continue prototype recovery workflow.
read -r -s -p "DEPLOYMENT_FINGERPRINT_KEY (64 hex characters, from your password manager): " fingerprint_key
# Provide the operator with status or guidance for prototype recovery workflow.
echo
# Gate prototype recovery workflow on the prerequisite expressed in this condition.
if [[ -z "$staff_secret" ||
  # Perform the next required step in prototype recovery workflow.
  ! "$products_key" =~ ^[A-Za-z0-9_-]{32,128}$ ||
  # Perform the next required step in prototype recovery workflow.
  ! "$eligibility_key" =~ ^[A-Za-z0-9_-]{32,128}$ ||
  # Perform the next required step in prototype recovery workflow.
  "$products_key" == "$eligibility_key" ||
  # Perform the next required step in prototype recovery workflow.
  ! "$fingerprint_key" =~ ^[0-9a-fA-F]{64}$ ]]; then
  # Perform the next required step in prototype recovery workflow.
  unset staff_secret products_key eligibility_key fingerprint_key
  # Provide the operator with status or guidance for prototype recovery workflow.
  echo "A required secret is empty, malformed, or duplicated. No Azure changes were made." >&2
  # Stop prototype recovery workflow when the current validation or operation cannot safely continue.
  exit 1
fi

# Confirm scope and cost impact before writing temporary secret material or deploying resources.
# Provide the operator with status or guidance for prototype recovery workflow.
echo "This will create or reconcile billable resources and restore permissions in:"
# Provide the operator with status or guidance for prototype recovery workflow.
echo "  Subscription: $subscription"
# Provide the operator with status or guidance for prototype recovery workflow.
echo "  Resource group: $resource_group ($location)"
# Provide the operator with status or guidance for prototype recovery workflow.
echo "  GitHub repository: $github_repo"
# Collect the operator input required to continue prototype recovery workflow.
read -r -p "Proceed with resource creation? Type yes: " confirm
# Gate prototype recovery workflow on the prerequisite expressed in this condition.
if [[ "$confirm" != yes ]]; then
  # Perform the next required step in prototype recovery workflow.
  unset staff_secret products_key eligibility_key fingerprint_key
  # Provide the operator with status or guidance for prototype recovery workflow.
  echo "Recovery cancelled."
  # Stop prototype recovery workflow when the current validation or operation cannot safely continue.
  exit 1
fi

# Keep secret material in a private temporary file, not in command arguments or simulated prompt input.
# Capture the validated setup config for subsequent prototype recovery workflow steps.
setup_config="$(mktemp "${TMPDIR:-/tmp}/mortgage-recovery-config.XXXXXXXX")"
# Manage local files required by prototype recovery workflow.
chmod 600 "$setup_config"
# Remove the private recovery configuration and clear secret variables on exit.
# Define a reusable operation for prototype recovery workflow.
cleanup() {
  # Manage local files required by prototype recovery workflow.
  rm -f -- "$setup_config"
  # Perform the next required step in prototype recovery workflow.
  unset staff_secret products_key eligibility_key fingerprint_key
}
# Coordinate a required shell operation in prototype recovery workflow.
trap cleanup EXIT
# Provide the operator with status or guidance for prototype recovery workflow.
printf '%s\n' "$subscription" "$tenant" "$resource_group" "$location" "$registry" "$sql_server" \
  "$storage" "$api_client_id" "$staff_client_id" "$staff_secret" "$products_key" \
  "$eligibility_key" "$github_repo" | bash infra/deployment/write-setup-config.sh "$setup_config"

# Run the same explicitly configured Azure deployment as the first-time setup path.
# Capture the validated AZURE RESOURCE GROUP for subsequent prototype recovery workflow steps.
export AZURE_RESOURCE_GROUP="$resource_group"
# Capture the validated AZURE CLIENT ID for subsequent prototype recovery workflow steps.
export AZURE_CLIENT_ID="$github_client_id"
# Capture the validated PROTOTYPE SETUP CONFIG for subsequent prototype recovery workflow steps.
PROTOTYPE_SETUP_CONFIG="$setup_config" bash infra/quickstart-deploy.sh

# Keep the stable key available only while initializing stack fingerprints.
# Capture the validated DEPLOYMENT FINGERPRINT KEY for subsequent prototype recovery workflow steps.
export DEPLOYMENT_FINGERPRINT_KEY="$fingerprint_key"
# Perform the next required step in prototype recovery workflow.
unset fingerprint_key
# Perform the next required step in prototype recovery workflow.
bash infra/deployment/finalize-prototype-setup.sh
# Perform the next required step in prototype recovery workflow.
unset DEPLOYMENT_FINGERPRINT_KEY

# Provide the operator with status or guidance for prototype recovery workflow.
echo "Resource-group recovery completed. Verify the customer and staff URLs printed by the quickstart."
echo "If using Resend, review the Resend setup guide and run bash infra/setup-resend.sh after restoring the vault."
