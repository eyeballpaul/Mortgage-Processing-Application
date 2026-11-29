#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail

# Grant the GitHub deployment identity narrowly conditioned role-assignment administration.
# Requires an existing group-scoped Contributor grant and explicit administrator confirmation.
# Fail fast when required configuration is unavailable for GitHub deployment identity permissions setup.
: "${AZURE_RESOURCE_GROUP:?Set AZURE_RESOURCE_GROUP to the dedicated prototype resource group}"
# Fail fast when required configuration is unavailable for GitHub deployment identity permissions setup.
: "${AZURE_CLIENT_ID:?Set AZURE_CLIENT_ID to the GitHub deployment application client ID}"

# Apply the GitHub deployment identity permissions setup step to every item in the declared set.
for command in az jq; do
  # Verify that each required command-line tool is installed before continuing.
  if ! command -v "$command" >/dev/null 2>&1; then
    # Provide the operator with status or guidance for GitHub deployment identity permissions setup.
    echo "Missing required command: $command" >&2
    # Stop GitHub deployment identity permissions setup when the current validation or operation cannot safely continue.
    exit 1
  fi
done

# Resolve and cross-check the actual Azure scope before changing role assignments.
# Capture the validated subscription for subsequent GitHub deployment identity permissions setup steps.
subscription="$(az account show --query id --output tsv)"
# Capture the validated tenant for subsequent GitHub deployment identity permissions setup steps.
tenant="$(az account show --query tenantId --output tsv)"
# Capture the validated group id for subsequent GitHub deployment identity permissions setup steps.
group_id="$(az group show --name "$AZURE_RESOURCE_GROUP" --query id --output tsv)"
# Capture the validated github principal for subsequent GitHub deployment identity permissions setup steps.
github_principal="$(az ad sp show --id "$AZURE_CLIENT_ID" --query id --output tsv)"
# Capture the canonical resource-group ID expected for the configured subscription for subsequent GitHub deployment identity permissions setup steps.
expected_group="/subscriptions/$subscription/resourceGroups/$AZURE_RESOURCE_GROUP"
# Gate GitHub deployment identity permissions setup on the prerequisite expressed in this condition.
if ! jq -en --arg actual "$group_id" --arg expected "$expected_group" \
  '($actual | ascii_downcase) == ($expected | ascii_downcase)' >/dev/null ||
  # Perform the next required step in GitHub deployment identity permissions setup.
  [[ ! "$github_principal" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
  # Provide the operator with status or guidance for GitHub deployment identity permissions setup.
  echo "The subscription, group, or deployment identity could not be verified." >&2
  # Stop GitHub deployment identity permissions setup when the current validation or operation cannot safely continue.
  exit 1
fi

# Resolve the five intended principals so the permission condition never uses mutable display names.
# Capture the validated identities for subsequent GitHub deployment identity permissions setup steps.
identities=()
# Apply the GitHub deployment identity permissions setup step to every item in the declared set.
for suffix in pull mortgages customer-sessions staff; do
  # Capture the validated principal for subsequent GitHub deployment identity permissions setup steps.
  principal="$(az identity show --name "mortgage-demo-env-$suffix" --resource-group "$AZURE_RESOURCE_GROUP" --query principalId --output tsv)"
  # Gate GitHub deployment identity permissions setup on the prerequisite expressed in this condition.
  if [[ ! "$principal" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
    # Provide the operator with status or guidance for GitHub deployment identity permissions setup.
    echo "Could not resolve the principal ID for mortgage-demo-env-$suffix." >&2
    # Stop GitHub deployment identity permissions setup when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Perform the next required step in GitHub deployment identity permissions setup.
  identities+=("$principal")
done

# Capture the validated principals for subsequent GitHub deployment identity permissions setup steps.
principals=("$github_principal" "${identities[@]}")
# Capture the validated unique principals for subsequent GitHub deployment identity permissions setup steps.
unique_principals="$(printf '%s\n' "${principals[@]}" | tr '[:upper:]' '[:lower:]' | sort -u | wc -l | tr -d ' ')"
# Gate GitHub deployment identity permissions setup on the prerequisite expressed in this condition.
if [[ "$unique_principals" != "${#principals[@]}" ]]; then
  # Provide the operator with status or guidance for GitHub deployment identity permissions setup.
  echo "The deployment and managed identity principals must all be distinct." >&2
  # Stop GitHub deployment identity permissions setup when the current validation or operation cannot safely continue.
  exit 1
fi

# Resolve built-in role IDs by name rather than relying on region- or tenant-specific assumptions.
# Capture the validated role names for subsequent GitHub deployment identity permissions setup steps.
role_names=(
  # Perform the next required step in GitHub deployment identity permissions setup.
  "AcrPush"
  # Perform the next required step in GitHub deployment identity permissions setup.
  "AcrPull"
  # Perform the next required step in GitHub deployment identity permissions setup.
  "Storage Blob Data Contributor"
  # Perform the next required step in GitHub deployment identity permissions setup.
  "Azure Service Bus Data Sender"
  # Perform the next required step in GitHub deployment identity permissions setup.
  "Azure Service Bus Data Receiver"
# Perform the next required step in GitHub deployment identity permissions setup.
)
# Capture the validated role ids for subsequent GitHub deployment identity permissions setup steps.
role_ids=()
# Apply the GitHub deployment identity permissions setup step to every item in the declared set.
for role_name in "${role_names[@]}"; do
  # Capture the validated role json for subsequent GitHub deployment identity permissions setup steps.
  role_json="$(az role definition list --name "$role_name" --output json)"
  # Capture the validated role id for subsequent GitHub deployment identity permissions setup steps.
  role_id="$(jq -er --arg name "$role_name" '
    [.[] | select(.roleName == $name)] |
    if length == 1 then
      .[0].name else error("Expected one built-in role definition") end
  ' <<< "$role_json")"
  # Gate deployment permissions setup on the prerequisite being checked here.
  if [[ ! "$role_id" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
    # Provide the operator with status or guidance for deployment permissions setup.
    echo "The built-in role ID for $role_name is invalid." >&2
    # Stop deployment permissions setup when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Perform the next required step in deployment permissions setup.
  role_ids+=("$role_id")
done

# Limit role-assignment administration to this explicit role/principal matrix.
roles_csv="$(IFS=,; echo "${role_ids[*]}")"
# Record state needed by subsequent steps in deployment permissions setup.
principals_csv="$(IFS=,; echo "${principals[*]}")"
# Record state needed by subsequent steps in deployment permissions setup.
condition="((ActionMatches{'Microsoft.Authorization/roleAssignments/write'} AND @Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$roles_csv} AND @Request[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$principals_csv}) OR (ActionMatches{'Microsoft.Authorization/roleAssignments/delete'} AND @Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$roles_csv} AND @Resource[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$principals_csv}))"

# Refuse to create a conditioned administrator role unless the expected Contributor grant exists.
assignments="$(az role assignment list --assignee-object-id "$github_principal" --scope "$group_id" --output json)"
# Gate deployment permissions setup on the prerequisite being checked here.
if ! jq -e 'type == "array"' <<< "$assignments" >/dev/null; then
  # Provide the operator with status or guidance for deployment permissions setup.
  echo "Azure returned an invalid role assignment list." >&2
  # Stop deployment permissions setup when the current validation or operation cannot safely continue.
  exit 1
fi
# Gate deployment permissions setup on the prerequisite being checked here.
if ! jq -e --arg scope "$group_id" '
  any(.[]; (.scope | ascii_downcase) == ($scope | ascii_downcase) and
    .roleDefinitionName == "Contributor" and (.condition == null or .condition == ""))
' <<< "$assignments" >/dev/null; then
  # Provide the operator with status or guidance for deployment permissions setup.
  echo "The GitHub deployment identity must have an unconditional Contributor assignment on this resource group. Re-run the quickstart or grant it through an Azure administrator." >&2
  # Stop deployment permissions setup when the current validation or operation cannot safely continue.
  exit 1
fi

# Record state needed by subsequent steps in deployment permissions setup.
admin_role=f58310d9-a9f6-439a-9e8d-f62e7b41a168
# Record state needed by subsequent steps in deployment permissions setup.
matching_admin="$(jq --arg scope "$group_id" --arg role "$admin_role" '
  [.[] | select((.scope | ascii_downcase) == ($scope | ascii_downcase) and
    (.roleDefinitionId | ascii_downcase | endswith("/" + $role)))]
' <<< "$assignments")"
case "$(jq 'length' <<< "$matching_admin")" in
  # Perform the next required step in deployment permissions setup.
  0)
    ;;
  # Perform the next required step in deployment permissions setup.
  1)
    # Gate deployment permissions setup on the prerequisite being checked here.
    if ! jq -e --arg condition "$condition" '
      (.[0].condition // "" | gsub("\\s"; "") | ascii_downcase) ==
        ($condition | gsub("\\s"; "") | ascii_downcase) and .[0].conditionVersion == "2.0"
    ' <<< "$matching_admin" >/dev/null; then
      # Provide the operator with status or guidance for deployment permissions setup.
      echo "A different group-scoped RBAC administrator condition already exists. It was not changed; review it with an Azure role administrator." >&2
      # Stop deployment permissions setup when the current validation or operation cannot safely continue.
      exit 1
    fi
    # Provide the operator with status or guidance for deployment permissions setup.
    echo "The expected group-scoped role-assignment condition is already present."
    # Stop deployment permissions setup when the current validation or operation cannot safely continue.
    exit 0
    ;;
  # Perform the next required step in deployment permissions setup.
  *)
    # Provide the operator with status or guidance for deployment permissions setup.
    echo "Multiple group-scoped RBAC administrator assignments exist for the deployment identity; review them before continuing." >&2
    # Stop deployment permissions setup when the current validation or operation cannot safely continue.
    exit 1
    ;;
esac

# Provide the operator with status or guidance for deployment permissions setup.
echo "Selected tenant: $tenant"
# Provide the operator with status or guidance for deployment permissions setup.
echo "Selected subscription: $subscription"
# Provide the operator with status or guidance for deployment permissions setup.
echo "Selected resource group: $group_id"
# Provide the operator with status or guidance for deployment permissions setup.
echo "GitHub deployment principal: $github_principal"
# Provide the operator with status or guidance for deployment permissions setup.
echo "This grants constrained role-assignment administration on the resource group."
# Provide the operator with status or guidance for deployment permissions setup.
echo "It allows each of five roles for each of five listed principals; inspect the condition before approval."
# Provide the operator with status or guidance for deployment permissions setup.
printf 'Condition: %s\n' "$condition"
# Collect the input required to continue deployment permissions setup.
read -r -p "Create the conditioned assignment? Type yes: " confirm
# Gate deployment permissions setup on the prerequisite being checked here.
if [[ "$confirm" != yes ]]; then
  # Provide the operator with status or guidance for deployment permissions setup.
  echo "Setup cancelled."
  # Stop deployment permissions setup when the current validation or operation cannot safely continue.
  exit 1
fi

# Create the least-privilege group-scoped assignment only after explicit administrator confirmation.
az role assignment create \
  --assignee-object-id "$github_principal" \
  --assignee-principal-type ServicePrincipal \
  --role "$admin_role" \
  --scope "$group_id" \
  --condition "$condition" \
  --condition-version 2.0 \
  --output none

# Read back the assignment and verify Azure stored the exact condition before reporting success.
updated="$(az role assignment list --assignee-object-id "$github_principal" --scope "$group_id" --output json)"
# Gate deployment permissions setup on the prerequisite being checked here.
if ! jq -e --arg scope "$group_id" --arg role "$admin_role" --arg condition "$condition" '
  any(.[]; (.scope | ascii_downcase) == ($scope | ascii_downcase) and
    (.roleDefinitionId | ascii_downcase | endswith("/" + $role)) and
    (.condition | gsub("\\s"; "") | ascii_downcase) ==
      ($condition | gsub("\\s"; "") | ascii_downcase) and .conditionVersion == "2.0")
' <<< "$updated" >/dev/null; then
  # Provide the operator with status or guidance for deployment permissions setup.
  echo "The conditioned assignment could not be verified; inspect Azure IAM before continuing." >&2
  # Stop deployment permissions setup when the current validation or operation cannot safely continue.
  exit 1
fi

# Provide the operator with status or guidance for deployment permissions setup.
echo "The GitHub deployment identity now has the expected group-scoped permissions."
