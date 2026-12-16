#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail

# Create a fresh prototype resource group, Entra applications, GitHub OIDC setup,
# application secrets and Azure deployment. This intentionally does not adopt existing setup.
# Perform the next required step in one-time Azure, Entra, and GitHub bootstrap.
cd "$(dirname "$0")/.."

# Validate all local prerequisites before creating any Azure or Entra resources.
# Apply the one-time Azure, Entra, and GitHub bootstrap step to every item in the declared set.
for command in az gh jq openssl curl uuidgen; do
  # Verify that each required command-line tool is installed before continuing.
  if ! command -v "$command" >/dev/null 2>&1; then
    # Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
    echo "Missing required command: $command" >&2
    # Stop one-time Azure, Entra, and GitHub bootstrap when the current validation or operation cannot safely continue.
    exit 1
  fi
done

# Require an interactive administrator context for Entra setup and Graph consent.
# Gate one-time Azure, Entra, and GitHub bootstrap on the prerequisite expressed in this condition.
if ! az account show --output none; then
  # Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
  echo "Sign in as an Azure and Entra administrator and select the target subscription first." >&2
  # Stop one-time Azure, Entra, and GitHub bootstrap when the current validation or operation cannot safely continue.
  exit 1
fi
# Gate one-time Azure, Entra, and GitHub bootstrap on the prerequisite expressed in this condition.
if ! gh auth status --hostname github.com >/dev/null; then
  # Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
  echo "Sign in to GitHub CLI with permission to manage this repository's variables and secrets." >&2
  # Stop one-time Azure, Entra, and GitHub bootstrap when the current validation or operation cannot safely continue.
  exit 1
fi

# Capture the validated subscription for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
subscription="$(az account show --query id --output tsv)"
# Capture the validated tenant for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
tenant="$(az account show --query tenantId --output tsv)"
# Capture the validated signed in user for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
signed_in_user="$(az ad signed-in-user show --query userPrincipalName --output tsv)"
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
echo "Selected subscription: $subscription"
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
echo "Selected tenant: $tenant"
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
echo "Signed-in Entra user: $signed_in_user"
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
echo "This creates Azure resources and Entra applications. Azure budgets do not cap spending."

# Collect the operator input required to continue one-time Azure, Entra, and GitHub bootstrap.
read -r -p "GitHub repository (owner/name): " github_repo
# Gate one-time Azure, Entra, and GitHub bootstrap on the prerequisite expressed in this condition.
if [[ ! "$github_repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
  # Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
  echo "Enter a GitHub repository as owner/name." >&2
  # Stop one-time Azure, Entra, and GitHub bootstrap when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the GitHub repository that will receive deployment configuration for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
github_repo="$(gh repo view "$github_repo" --json nameWithOwner --jq .nameWithOwner)"
# Collect the operator input required to continue one-time Azure, Entra, and GitHub bootstrap.
read -r -p "Staff user's Entra sign-in (UPN): " staff_upn
# Gate one-time Azure, Entra, and GitHub bootstrap on the prerequisite expressed in this condition.
if [[ -z "$staff_upn" || "$staff_upn" == *$'\n'* ]]; then
  # Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
  echo "A staff user's Entra UPN is required." >&2
  # Stop one-time Azure, Entra, and GitHub bootstrap when the current validation or operation cannot safely continue.
  exit 1
fi
# Collect the operator input required to continue one-time Azure, Entra, and GitHub bootstrap.
read -r -p "New resource group name: " resource_group
# Gate one-time Azure, Entra, and GitHub bootstrap on the prerequisite expressed in this condition.
if [[ ! "$resource_group" =~ ^[A-Za-z0-9._\(\)-]{1,90}$ ]]; then
  # Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
  echo "The resource group name contains unsupported characters." >&2
  # Stop one-time Azure, Entra, and GitHub bootstrap when the current validation or operation cannot safely continue.
  exit 1
fi
# Gate one-time Azure, Entra, and GitHub bootstrap on the prerequisite expressed in this condition.
if [[ "$(az group exists --name "$resource_group" --output tsv)" != false ]]; then
  # Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
  echo "That resource group already exists. Fresh bootstrap requires a missing group; inspect the current setup before proceeding." >&2
  # Stop one-time Azure, Entra, and GitHub bootstrap when the current validation or operation cannot safely continue.
  exit 1
fi

# Apply the one-time Azure, Entra, and GitHub bootstrap step to every item in the declared set.
for display_name in "Mortgage API" "Staff Web" "GitHub deployment"; do
  # Capture the validated existing for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
  existing="$(az ad app list --filter "displayName eq '$display_name'" --all --output json)"
  # Gate one-time Azure, Entra, and GitHub bootstrap on the prerequisite expressed in this condition.
  if [[ "$(jq --arg name "$display_name" '[.[] | select(.displayName == $name)] | length' <<< "$existing")" != 0 ]]; then
    # Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
    echo "An app registration named '$display_name' already exists. This fresh bootstrap will not adopt or overwrite it; inspect the existing setup before proceeding." >&2
    # Stop one-time Azure, Entra, and GitHub bootstrap when the current validation or operation cannot safely continue.
    exit 1
  fi
done

# Capture the validated suffix for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
suffix="$(python3 -c 'import secrets; print(f"{secrets.randbelow(10000):04d}")')"
# Collect the operator input required to continue one-time Azure, Entra, and GitHub bootstrap.
read -r -p "Azure region [uksouth]: " location
# Capture the Azure region selected for the deployment for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
location="${location:-uksouth}"
# Collect the operator input required to continue one-time Azure, Entra, and GitHub bootstrap.
read -r -p "Globally unique registry name [crpdmortgageprototype$suffix]: " registry
# Capture the Azure Container Registry login server for image validation for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
registry="${registry:-crpdmortgageprototype$suffix}"
# Collect the operator input required to continue one-time Azure, Entra, and GitHub bootstrap.
read -r -p "SQL server name [sql-pd-mortgage-prototype-$suffix]: " sql_server
# Capture the validated sql server for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
sql_server="${sql_server:-sql-pd-mortgage-prototype-$suffix}"
# Collect the operator input required to continue one-time Azure, Entra, and GitHub bootstrap.
read -r -p "Storage account name [stpdmortgagedocs$suffix]: " storage
# Capture the validated storage for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
storage="${storage:-stpdmortgagedocs$suffix}"
analysis_account="${storage}-ai"
training_storage="stpdmortgagetraining$suffix"
service_bus="sb-pd-mortgage-prototype-$suffix"
# Gate one-time Azure, Entra, and GitHub bootstrap on the prerequisite expressed in this condition.
if [[ ! "$registry" =~ ^[a-z0-9]{5,50}$ || ! "$sql_server" =~ ^[a-z0-9][a-z0-9-]{0,61}[a-z0-9]$ ||
  # Perform the next required step in one-time Azure, Entra, and GitHub bootstrap.
  ! "$storage" =~ ^[a-z0-9]{3,24}$ ]]; then
  # Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
  echo "The registry, SQL server, or storage account name is invalid." >&2
  # Stop one-time Azure, Entra, and GitHub bootstrap when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the validated staff user id for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
staff_user_id="$(az ad user show --id "$staff_upn" --query id --output tsv)"
# Gate one-time Azure, Entra, and GitHub bootstrap on the prerequisite expressed in this condition.
if [[ ! "$staff_user_id" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
  # Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
  echo "The staff user could not be resolved to a directory object ID." >&2
  # Stop one-time Azure, Entra, and GitHub bootstrap when the current validation or operation cannot safely continue.
  exit 1
fi

# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
echo "The setup will create a resource group and three Entra app registrations."
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
echo "It will configure GitHub OIDC, grant the documented app permissions, and create billable Azure resources."
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
echo "Selected group: $resource_group ($location)"
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
echo "Selected GitHub repository: $github_repo"
# Collect the operator input required to continue one-time Azure, Entra, and GitHub bootstrap.
read -r -p "Continue? Type yes: " initial_confirm
# Gate one-time Azure, Entra, and GitHub bootstrap on the prerequisite expressed in this condition.
if [[ "$initial_confirm" != yes ]]; then
  # Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
  echo "Setup cancelled."
  # Stop one-time Azure, Entra, and GitHub bootstrap when the current validation or operation cannot safely continue.
  exit 1
fi

# Install cleanup before the first Azure mutation so failures never leave credential files behind.
# Capture the validated credential file for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
credential_file="$(mktemp "${TMPDIR:-/tmp}/mortgage-federated-credential.XXXXXXXX")"
# Manage local files required by one-time Azure, Entra, and GitHub bootstrap.
chmod 600 "$credential_file"
# Capture the validated setup config for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
setup_config=""
# Capture the validated bootstrap phase for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
bootstrap_phase="preparing the Azure and Entra setup"
# On any exit, remove temporary credentials and explain which setup phase stopped.
# Define a reusable operation for one-time Azure, Entra, and GitHub bootstrap.
cleanup() {
  # Capture the exit status of the operation being handled for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
  local status=$?
  # Manage local files required by one-time Azure, Entra, and GitHub bootstrap.
  rm -f -- "$credential_file"
  # Gate one-time Azure, Entra, and GitHub bootstrap on the prerequisite expressed in this condition.
  if [[ -n "$setup_config" ]]; then
    # Manage local files required by one-time Azure, Entra, and GitHub bootstrap.
    rm -f -- "$setup_config"
  fi
  # Perform the next required step in one-time Azure, Entra, and GitHub bootstrap.
  unset staff_secret products_key eligibility_key deployment_fingerprint_key
  # Gate one-time Azure, Entra, and GitHub bootstrap on the prerequisite expressed in this condition.
  if [[ "$status" != 0 ]]; then
    # Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
    echo "Bootstrap stopped while $bootstrap_phase. Partial Azure, Entra or GitHub state may remain; inspect it before retrying." >&2
    # Gate one-time Azure, Entra, and GitHub bootstrap on the prerequisite expressed in this condition.
    if [[ "$bootstrap_phase" == "preparing Azure deployment" ||
      # Perform the next required step in one-time Azure, Entra, and GitHub bootstrap.
      "$bootstrap_phase" == "deploying Azure resources" ||
      # Perform the next required step in one-time Azure, Entra, and GitHub bootstrap.
      "$bootstrap_phase" == "finalizing Azure permissions" ]]; then
      # Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
      echo "All GitHub setup values were saved before deployment. If they remain intact, rerun infra/recover-prototype.sh to reconcile the dedicated resource group." >&2
    # Handle the fallback path when the preceding prerequisite did not pass.
    else
      # Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
      echo "Do not rerun fresh bootstrap while any of its app registrations or repository settings remain; it intentionally refuses to adopt them." >&2
    fi
  fi
  # Stop one-time Azure, Entra, and GitHub bootstrap when the current validation or operation cannot safely continue.
  return "$status"
}
# Coordinate a required shell operation in one-time Azure, Entra, and GitHub bootstrap.
trap cleanup EXIT

# Capture the validated repo json for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
repo_json="$(gh api "repos/$github_repo" --jq '{owner:.owner.login,owner_id:.owner.id,name:.name,id:.id}')"
# Capture the validated owner for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
owner="$(jq -er '.owner' <<< "$repo_json")"
# Capture the validated owner id for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
owner_id="$(jq -er '.owner_id | tostring' <<< "$repo_json")"
# Capture the validated repo name for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
repo_name="$(jq -er '.name' <<< "$repo_json")"
# Capture the validated repo id for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
repo_id="$(jq -er '.id | tostring' <<< "$repo_json")"
# Capture the validated oidc subject for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
oidc_subject="repo:$owner@$owner_id/$repo_name@$repo_id:ref:refs/heads/main"

# Generate stable-per-setup identifiers for the API scope and app roles.
# Capture the validated api scope id for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
api_scope_id="$(uuidgen | tr '[:upper:]' '[:lower:]')"
# Capture the validated customer role id for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
customer_role_id="$(uuidgen | tr '[:upper:]' '[:lower:]')"
# Capture the validated api staff role id for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
api_staff_role_id="$(uuidgen | tr '[:upper:]' '[:lower:]')"
# Capture the validated web staff role id for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
web_staff_role_id="$(uuidgen | tr '[:upper:]' '[:lower:]')"
web_admin_role_id="$(uuidgen | tr '[:upper:]' '[:lower:]')"

# Create the isolated prototype group before registering its application identities.
# Capture the validated bootstrap phase for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
bootstrap_phase="creating the resource group and Entra applications"
# Apply or configure the Azure state needed for one-time Azure, Entra, and GitHub bootstrap.
az group create --name "$resource_group" --location "$location" --output none

# Create an Entra app registration and return only its directory object and client IDs.
# Define a reusable operation for one-time Azure, Entra, and GitHub bootstrap.
create_app() {
  # Capture the validated display name for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
  local display_name="$1" app_json
  # Capture the validated app json for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
  app_json="$(az ad app create --display-name "$display_name" --sign-in-audience AzureADMyOrg --output json)"
  # Extract or validate structured deployment state for one-time Azure, Entra, and GitHub bootstrap.
  jq -er '{objectId:.id,clientId:.appId} | select(.objectId != null and .clientId != null)' <<< "$app_json"
}

# Wait for Entra to finish creating the service principal after app registration.
# Define a reusable operation for one-time Azure, Entra, and GitHub bootstrap.
wait_for_service_principal() {
  # Capture the application client identifier used by the deployment for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
  local client_id="$1" output=""
  # Apply the one-time Azure, Entra, and GitHub bootstrap step to every item in the declared set.
  for ((attempt=1; attempt<=12; attempt++)); do
    # Gate one-time Azure, Entra, and GitHub bootstrap on the prerequisite expressed in this condition.
    if output="$(az ad sp show --id "$client_id" --output json 2>/dev/null)"; then
      # Extract or validate structured deployment state for one-time Azure, Entra, and GitHub bootstrap.
      jq -er '.id | select(type == "string" and length > 0)' <<< "$output"
      # Stop one-time Azure, Entra, and GitHub bootstrap when the current validation or operation cannot safely continue.
      return
    fi
    # Coordinate a required shell operation in one-time Azure, Entra, and GitHub bootstrap.
    sleep 5
  done
  # Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
  echo "Timed out waiting for service principal $client_id." >&2
  # Stop one-time Azure, Entra, and GitHub bootstrap when the current validation or operation cannot safely continue.
  return 1
}

# Create the tenant service principal, then wait until Azure can return its ID.
# Define a reusable operation for one-time Azure, Entra, and GitHub bootstrap.
create_service_principal() {
  # Capture the application client identifier used by the deployment for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
  local client_id="$1"
  # Apply or configure the Azure state needed for one-time Azure, Entra, and GitHub bootstrap.
  az ad sp create --id "$client_id" --output none
  # Perform the next required step in one-time Azure, Entra, and GitHub bootstrap.
  wait_for_service_principal "$client_id"
}

# Register the API's delegated staff scope and app roles used by customer and staff clients.
# Capture the validated new api for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
new_api="$(create_app "Mortgage API")"
# Capture the validated api object id for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
api_object_id="$(jq -er '.objectId' <<< "$new_api")"
# Capture the validated api client id for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
api_client_id="$(jq -er '.clientId' <<< "$new_api")"
# Capture the validated api config for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
api_config="$(jq -n \
  --arg identifier "api://$api_client_id" \
  --arg scope "$api_scope_id" \
  --arg customer "$customer_role_id" \
  --arg staff "$api_staff_role_id" '{
    identifierUris: [$identifier],
    api: {
      requestedAccessTokenVersion: 2,
      oauth2PermissionScopes: [{
        id: $scope,
        adminConsentDisplayName: "Access Mortgage API as staff",
        adminConsentDescription: "Allow the staff application to call the Mortgage API as the signed-in staff user.",
        isEnabled: true,
        type: "Admin",
        userConsentDisplayName: null,
        userConsentDescription: null,
        value: "Mortgage.Staff"
      }]
    },
    appRoles: [
      {allowedMemberTypes:["Application"],description:"Access customer mortgage sessions.",displayName:"Mortgage Customer",id:$customer,isEnabled:true,value:"MortgageCustomer"},
      {allowedMemberTypes:["User"],description:"Access staff mortgage operations.",displayName:"Mortgage Staff",id:$staff,isEnabled:true,value:"MortgageStaff"}
    ]
  }')"
# Apply or configure the Azure state needed for one-time Azure, Entra, and GitHub bootstrap.
az rest --method patch --url "https://graph.microsoft.com/v1.0/applications/$api_object_id" --body "$api_config" --output none
# Capture the validated api sp id for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
api_sp_id="$(create_service_principal "$api_client_id")"

# Register the staff web client for OIDC sign-in and delegated Mortgage API access.
# Capture the validated new staff for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
new_staff="$(create_app "Staff Web")"
# Capture the validated staff object id for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
staff_object_id="$(jq -er '.objectId' <<< "$new_staff")"
# Capture the validated staff client id for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
staff_client_id="$(jq -er '.clientId' <<< "$new_staff")"
# Capture the validated staff config for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
staff_config="$(jq -n \
  --arg scope "$api_scope_id" \
  --arg api "$api_client_id" \
  --arg role "$web_staff_role_id" \
  --arg admin "$web_admin_role_id" '{
    web: {
      redirectUris:["https://localhost:7241/signin-oidc"],
      implicitGrantSettings:{enableIdTokenIssuance:true}
    },
    requiredResourceAccess:[{
      resourceAppId:$api,
      resourceAccess:[{id:$scope,type:"Scope"}]
    }],
    appRoles:[
      {allowedMemberTypes:["User"],description:"Access the staff mortgage application.",displayName:"Mortgage Staff",id:$role,isEnabled:true,value:"MortgageStaff"},
      {allowedMemberTypes:["User"],description:"Access staff administration tools.",displayName:"Mortgage Admin",id:$admin,isEnabled:true,value:"MortgageAdmin"}
    ]
  }')"
# Apply or configure the Azure state needed for one-time Azure, Entra, and GitHub bootstrap.
az rest --method patch --url "https://graph.microsoft.com/v1.0/applications/$staff_object_id" --body "$staff_config" --output none
# Capture the validated staff sp id for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
staff_sp_id="$(create_service_principal "$staff_client_id")"

# Register a separate federated deployment identity restricted to the main branch.
# Capture the validated new deployment for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
new_deployment="$(create_app "GitHub deployment")"
# Capture the validated deployment object id for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
deployment_object_id="$(jq -er '.objectId' <<< "$new_deployment")"
# Capture the validated deployment client id for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
deployment_client_id="$(jq -er '.clientId' <<< "$new_deployment")"
# Capture the validated deployment sp id for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
deployment_sp_id="$(create_service_principal "$deployment_client_id")"

# Pass the restricted OIDC subject definition to Azure CLI through the private file.
# Extract or validate structured deployment state for one-time Azure, Entra, and GitHub bootstrap.
jq -n --arg subject "$oidc_subject" '{
  name:"github-main-immutable",
  issuer:"https://token.actions.githubusercontent.com",
  subject:$subject,
  audiences:["api://AzureADTokenExchange"]
}' > "$credential_file"
# Configure GitHub's immutable main-branch subject and the deployment app's Graph permissions.
# Capture the validated bootstrap phase for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
bootstrap_phase="configuring GitHub federation and Graph permissions"
# Apply or configure the Azure state needed for one-time Azure, Entra, and GitHub bootstrap.
az ad app federated-credential create --id "$deployment_object_id" --parameters "$credential_file" --output none

# Capture the validated graph api id for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
graph_api_id=00000003-0000-0000-c000-000000000000
# Capture the validated graph read all for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
graph_read_all=9a5d68dd-52b0-4cc2-bd40-abcf44ac3a30
# Capture the validated graph owned by for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
graph_owned_by=18a4783c-866b-4cc7-a460-3d5e5662c884
# Capture the validated deployment graph config for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
deployment_graph_config="$(jq -n --arg graph "$graph_api_id" --arg read "$graph_read_all" --arg owned "$graph_owned_by" '{
  requiredResourceAccess:[{
    resourceAppId:$graph,
    resourceAccess:[{id:$read,type:"Role"},{id:$owned,type:"Role"}]
  }]
}')"
# Use the Azure or GitHub result required by one-time setup.
az rest --method patch --url "https://graph.microsoft.com/v1.0/applications/$deployment_object_id" \
  --body "$deployment_graph_config" --output none
# Provide the operator with status or guidance for one-time setup.
echo "Granting Microsoft Graph application permissions now. This requires an authorized Entra administrator."
# Record state needed by subsequent steps in one-time setup.
bootstrap_phase="granting Entra administrator consent and assigning staff roles"
# Use the Azure or GitHub result required by one-time setup.
az ad app permission admin-consent --id "$deployment_client_id" --output none

# Provide the operator with status or guidance for one-time setup.
echo "Granting the staff app's Mortgage.Staff delegated permission. This requires authorized admin consent."
# Apply or configure the Azure state needed for one-time Azure, Entra, and GitHub bootstrap.
az ad app permission admin-consent --id "$staff_client_id" --output none
# Apply or configure the Azure state needed for one-time Azure, Entra, and GitHub bootstrap.
az ad app owner add --id "$staff_client_id" --owner-object-id "$deployment_sp_id" --output none

# Assign a staff app role only when the user does not already have that assignment.
# Define a reusable operation for one-time Azure, Entra, and GitHub bootstrap.
assign_staff_role() {
  # Capture the validated resource sp for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
  local resource_sp="$1" role_id="$2" list body
  # Capture the validated list for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
  list="$(az rest --method get --url "https://graph.microsoft.com/v1.0/servicePrincipals/$resource_sp/appRoleAssignedTo" --output json)"
  # Gate one-time Azure, Entra, and GitHub bootstrap on the prerequisite expressed in this condition.
  if ! jq -e --arg user "$staff_user_id" --arg resource "$resource_sp" --arg role "$role_id" \
    'any(.value[]; .principalId == $user and .resourceId == $resource and .appRoleId == $role)' <<< "$list" >/dev/null; then
    # Capture the validated body for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
    body="$(jq -n --arg user "$staff_user_id" --arg resource "$resource_sp" --arg role "$role_id" \
      '{principalId:$user,resourceId:$resource,appRoleId:$role}')"
    # Apply or configure the Azure state needed for one-time Azure, Entra, and GitHub bootstrap.
    az rest --method post --url "https://graph.microsoft.com/v1.0/servicePrincipals/$resource_sp/appRoleAssignedTo" \
      --body "$body" --output none
  fi
}
# Perform the next required step in one-time Azure, Entra, and GitHub bootstrap.
assign_staff_role "$api_sp_id" "$api_staff_role_id"
# Perform the next required step in one-time Azure, Entra, and GitHub bootstrap.
assign_staff_role "$staff_sp_id" "$web_staff_role_id"

# Generate secrets only after permissions and app roles are configured; reveal once for safekeeping.
# Capture the validated bootstrap phase for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
bootstrap_phase="creating and saving application secrets"
# Capture the validated staff credentials for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
staff_credentials="$(az ad app credential reset --id "$staff_client_id" --append --display-name "Mortgage prototype Staff Web" --years 1 --output json)"
# Capture the validated staff secret for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
staff_secret="$(jq -er '.password | select(type == "string" and length > 0)' <<< "$staff_credentials")"
# Capture the validated products key for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
products_key="$(openssl rand -hex 32)"
# Capture the validated eligibility key for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
eligibility_key="$(openssl rand -hex 32)"
# Capture the validated deployment fingerprint key for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
deployment_fingerprint_key="$(openssl rand -hex 32)"

# Display newly generated secrets exactly once so the administrator can save them safely.
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
echo
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
echo "Save these generated values in your password manager now; they cannot be retrieved from GitHub later."
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
printf 'STAFF_CLIENT_SECRET=%s\n' "$staff_secret"
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
printf 'PRODUCTS_API_KEY=%s\n' "$products_key"
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
printf 'ELIGIBILITY_API_KEY=%s\n' "$eligibility_key"
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
printf 'DEPLOYMENT_FINGERPRINT_KEY=%s\n' "$deployment_fingerprint_key"
# Collect the operator input required to continue one-time Azure, Entra, and GitHub bootstrap.
read -r -p "Have you saved all four values securely? Type yes to continue: " secrets_saved
# Gate one-time Azure, Entra, and GitHub bootstrap on the prerequisite expressed in this condition.
if [[ "$secrets_saved" != yes ]]; then
  # Perform the next required step in one-time Azure, Entra, and GitHub bootstrap.
  unset staff_secret products_key eligibility_key deployment_fingerprint_key
  # Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
  echo "Setup stopped. Entra applications have been created; save the values before continuing." >&2
  # Stop one-time Azure, Entra, and GitHub bootstrap when the current validation or operation cannot safely continue.
  exit 1
fi

# Store secrets via stdin so they are not included in gh command arguments.
# Define a reusable operation for one-time Azure, Entra, and GitHub bootstrap.
set_repo_secret() {
  # Capture the validated name for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
  local name="$1" value="$2"
  # Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
  printf '%s' "$value" | gh secret set "$name" --repo "$github_repo"
}
# Capture the validated bootstrap phase for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
bootstrap_phase="saving secrets and variables in GitHub"
# Perform the next required step in one-time Azure, Entra, and GitHub bootstrap.
set_repo_secret STAFF_CLIENT_SECRET "$staff_secret"
# Perform the next required step in one-time Azure, Entra, and GitHub bootstrap.
set_repo_secret PRODUCTS_API_KEY "$products_key"
# Perform the next required step in one-time Azure, Entra, and GitHub bootstrap.
set_repo_secret ELIGIBILITY_API_KEY "$eligibility_key"
# Perform the next required step in one-time Azure, Entra, and GitHub bootstrap.
set_repo_secret DEPLOYMENT_FINGERPRINT_KEY "$deployment_fingerprint_key"
# Apply or configure the GitHub state needed for one-time Azure, Entra, and GitHub bootstrap.
gh variable set AZURE_CLIENT_ID --repo "$github_repo" --body "$deployment_client_id"
# Apply or configure the GitHub state needed for one-time Azure, Entra, and GitHub bootstrap.
gh variable set AZURE_TENANT_ID --repo "$github_repo" --body "$tenant"
# Apply or configure the GitHub state needed for one-time Azure, Entra, and GitHub bootstrap.
gh variable set AZURE_SUBSCRIPTION_ID --repo "$github_repo" --body "$subscription"
# Apply or configure the GitHub state needed for one-time Azure, Entra, and GitHub bootstrap.
gh variable set AZURE_RESOURCE_GROUP --repo "$github_repo" --body "$resource_group"
# Apply or configure the GitHub state needed for one-time Azure, Entra, and GitHub bootstrap.
gh variable set AZURE_CONTAINER_REGISTRY --repo "$github_repo" --body "$registry"
# Apply or configure the GitHub state needed for one-time Azure, Entra, and GitHub bootstrap.
gh variable set AZURE_SQL_SERVER --repo "$github_repo" --body "$sql_server"
# Apply or configure the GitHub state needed for one-time Azure, Entra, and GitHub bootstrap.
gh variable set AZURE_STORAGE_ACCOUNT --repo "$github_repo" --body "$storage"
gh variable set AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT --repo "$github_repo" --body "$analysis_account"
gh variable set AZURE_TRAINING_STORAGE_ACCOUNT --repo "$github_repo" --body "$training_storage"
gh variable set AZURE_SERVICE_BUS_NAMESPACE --repo "$github_repo" --body "$service_bus"
# Apply or configure the GitHub state needed for one-time Azure, Entra, and GitHub bootstrap.
gh variable set MORTGAGE_API_CLIENT_ID --repo "$github_repo" --body "$api_client_id"
# Apply or configure the GitHub state needed for one-time Azure, Entra, and GitHub bootstrap.
gh variable set STAFF_CLIENT_ID --repo "$github_repo" --body "$staff_client_id"
gh variable set AZURE_RESOURCE_NAMING_VERSION --repo "$github_repo" --body "2"

# Show identifiers (not secrets) after GitHub's repository configuration is complete.
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
echo
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
echo "Created app registrations:"
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
echo "  Mortgage API client ID: $api_client_id"
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
echo "  Staff Web client ID: $staff_client_id"
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
echo "  GitHub deployment client ID: $deployment_client_id"
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
echo "The GitHub OIDC subject is restricted to $github_repo on main."
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
echo "A failure from this point can leave Azure/Entra resources in place. Inspect before retrying."

# Store the deployment inputs in a mode-0600 file rather than a simulated prompt stream.
# Capture the validated bootstrap phase for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
bootstrap_phase="preparing Azure deployment"
# Capture the validated setup config for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
setup_config="$(mktemp "${TMPDIR:-/tmp}/mortgage-bootstrap-config.XXXXXXXX")"
# Manage local files required by one-time Azure, Entra, and GitHub bootstrap.
chmod 600 "$setup_config"
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
printf '%s\n' "$subscription" "$tenant" "$resource_group" "$location" "$registry" "$sql_server" \
  "$storage" "$api_client_id" "$staff_client_id" "$staff_secret" "$products_key" \
  "$eligibility_key" "$github_repo" | bash infra/deployment/write-setup-config.sh "$setup_config"
# Perform the next required step in one-time Azure, Entra, and GitHub bootstrap.
unset staff_secret products_key eligibility_key

# Reuse the same deployment entry point and finalizer as resource-group recovery.
# Capture the validated bootstrap phase for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
bootstrap_phase="deploying Azure resources"
# Capture the validated AZURE RESOURCE GROUP for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
export AZURE_RESOURCE_GROUP="$resource_group"
# Capture the validated AZURE CLIENT ID for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
export AZURE_CLIENT_ID="$deployment_client_id"
export AZURE_STORAGE_ACCOUNT="$storage"
export AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT="$analysis_account"
export AZURE_TRAINING_STORAGE_ACCOUNT="$training_storage"
export AZURE_SERVICE_BUS_NAMESPACE="$service_bus"
# Capture the validated PROTOTYPE SETUP CONFIG for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
PROTOTYPE_SETUP_CONFIG="$setup_config" bash infra/quickstart-deploy.sh
# Manage local files required by one-time Azure, Entra, and GitHub bootstrap.
rm -f -- "$setup_config"
# Capture the validated setup config for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
setup_config=""

# Initialize stable stack ownership using the administrator-generated fingerprint key.
# Capture the validated bootstrap phase for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
bootstrap_phase="finalizing Azure permissions"
# Capture the validated DEPLOYMENT FINGERPRINT KEY for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
export DEPLOYMENT_FINGERPRINT_KEY="$deployment_fingerprint_key"
# Perform the next required step in one-time Azure, Entra, and GitHub bootstrap.
bash infra/deployment/finalize-prototype-setup.sh
# Perform the next required step in one-time Azure, Entra, and GitHub bootstrap.
unset DEPLOYMENT_FINGERPRINT_KEY deployment_fingerprint_key

# Capture the validated bootstrap phase for subsequent one-time Azure, Entra, and GitHub bootstrap steps.
bootstrap_phase="complete"
# Provide the operator with status or guidance for one-time Azure, Entra, and GitHub bootstrap.
echo "Fresh prototype setup completed. Test both applications and retain the generated secrets securely."
echo "For optional free Resend demo emails, run bash infra/setup-resend.sh after reviewing the Resend setup guide."
