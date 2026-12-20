#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail

# Grant the GitHub deployment identity narrowly conditioned role-assignment administration.
# Requires an existing group-scoped Contributor grant and explicit administrator confirmation.
# Fail fast when required configuration is unavailable for GitHub deployment identity permissions setup.
: "${AZURE_RESOURCE_GROUP:?Set AZURE_RESOURCE_GROUP to the dedicated prototype resource group}"
# Fail fast when required configuration is unavailable for GitHub deployment identity permissions setup.
: "${AZURE_CLIENT_ID:?Set AZURE_CLIENT_ID to the GitHub deployment application client ID}"
: "${AZURE_STORAGE_ACCOUNT:?Set AZURE_STORAGE_ACCOUNT to the prototype document storage account name}"
if [[ ! "$AZURE_STORAGE_ACCOUNT" =~ ^[a-z0-9]{3,24}$ ]]; then
  echo "AZURE_STORAGE_ACCOUNT must be a lowercase Azure storage account name." >&2
  exit 1
fi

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

# The service identity must exist before the administrator can constrain its Blob reader grant.
ai_name="${AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT:-${AZURE_STORAGE_ACCOUNT}-ai}"
accounts="$(az cognitiveservices account list --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
ai_count="$(jq -er --arg name "$ai_name" 'if type == "array" then [.[] | select(.name == $name)] | length else error("Invalid AI account list") end' <<< "$accounts")"
if [[ "$ai_count" == 0 ]]; then
  echo "The F0 Document Intelligence account $ai_name must be created before its identity can be authorized."
  read -r -p "Create this free-tier account? Type yes: " confirm
  if [[ "$confirm" != yes ]]; then
    echo "Setup cancelled."
    exit 1
  fi
  location="$(az group show --name "$AZURE_RESOURCE_GROUP" --query location --output tsv)"
  script_dir="$(cd "$(dirname "$0")" && pwd)"
  az deployment group create --resource-group "$AZURE_RESOURCE_GROUP" --name mortgage-document-ai-identity \
    --template-file "$script_dir/document-analysis/account.bicep" \
    --parameters "name=$ai_name" "location=$location" \
      'tags={"application":"pd-mortgages-demo","managedBy":"bicep"}' --output none
elif [[ "$ai_count" != 1 ]]; then
  echo "The Document Intelligence account listing is ambiguous." >&2
  exit 1
fi
ai_account="$(az cognitiveservices account show --resource-group "$AZURE_RESOURCE_GROUP" --name "$ai_name" --output json)"
if ! jq -e --arg id "$group_id/providers/Microsoft.CognitiveServices/accounts/$ai_name" '
  (.id | ascii_downcase) == ($id | ascii_downcase) and .kind == "FormRecognizer" and
  .sku.name == "F0" and .tags.application == "pd-mortgages-demo" and .tags.managedBy == "bicep" and
  .properties.disableLocalAuth == true and (.identity.principalId | type == "string")
' <<< "$ai_account" >/dev/null; then
  echo "The Document Intelligence account does not match the expected F0 resource; no role assignment was changed." >&2
  exit 1
fi
ai_principal="$(jq -r '.identity.principalId' <<< "$ai_account")"
if [[ ! "$ai_principal" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
  echo "Could not resolve the Document Intelligence managed identity." >&2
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
if printf '%s\n' "${principals[@]}" | grep -iqFx "$ai_principal"; then
  echo "The Document Intelligence identity must be distinct from the deployment and application identities." >&2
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
  "Storage Blob Data Reader"
  "Cognitive Services User"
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
roles_csv="$(IFS=,; echo "${role_ids[*]:0:5}")"
# Record state needed by subsequent steps in deployment permissions setup.
principals_csv="$(IFS=,; echo "${principals[*]}")"
# Record state needed by subsequent steps in deployment permissions setup.
condition="((ActionMatches{'Microsoft.Authorization/roleAssignments/write'} AND @Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$roles_csv} AND @Request[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$principals_csv}) OR (ActionMatches{'Microsoft.Authorization/roleAssignments/delete'} AND @Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$roles_csv} AND @Resource[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$principals_csv}))"
old_condition="$condition"
ai_extra="((ActionMatches{'Microsoft.Authorization/roleAssignments/write'} AND ((@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${role_ids[6]}} AND @Request[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$github_principal,${identities[1]}}) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${role_ids[5]}} AND @Request[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$ai_principal}))) OR (ActionMatches{'Microsoft.Authorization/roleAssignments/delete'} AND ((@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${role_ids[6]}} AND @Resource[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$github_principal,${identities[1]}}) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${role_ids[5]}} AND @Resource[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$ai_principal}))))"
condition="($old_condition) OR ($ai_extra)"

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
update_existing=false
case "$(jq 'length' <<< "$matching_admin")" in
  # Perform the next required step in deployment permissions setup.
  0)
    ;;
  # Perform the next required step in deployment permissions setup.
  1)
    # Gate deployment permissions setup on the prerequisite being checked here.
    if jq -e --arg condition "$condition" '
      (.[0].condition // "" | gsub("\\s"; "") | ascii_downcase) ==
        ($condition | gsub("\\s"; "") | ascii_downcase) and .[0].conditionVersion == "2.0"
    ' <<< "$matching_admin" >/dev/null; then
      echo "The expected group-scoped role-assignment condition is already present."
      exit 0
    elif jq -e --arg condition "$old_condition" '
      (.[0].condition // "" | gsub("\\s"; "") | ascii_downcase) ==
        ($condition | gsub("\\s"; "") | ascii_downcase) and .[0].conditionVersion == "2.0"
    ' <<< "$matching_admin" >/dev/null; then
      update_existing=true
    else
      # Existing environments may already have the exact notification extension.
      publisher="$(az identity show --name mortgage-demo-env-outbox-publisher --resource-group "$AZURE_RESOURCE_GROUP" --query principalId --output tsv)"
      worker="$(az identity show --name mortgage-demo-env-notifications --resource-group "$AZURE_RESOURCE_GROUP" --query principalId --output tsv)"
      scaler="$(az identity show --name mortgage-demo-env-notifications-scaler --resource-group "$AZURE_RESOURCE_GROUP" --query principalId --output tsv)"
      for principal in "$publisher" "$worker" "$scaler"; do
        if [[ ! "$principal" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
          echo "A notification identity could not be verified." >&2
          exit 1
        fi
      done
      # Use the same resolved Service Bus role IDs as the original matrix.
      sender="${role_ids[3]}"
      receiver="${role_ids[4]}"
      owner=090c5cfd-751d-490a-894a-3ce6f1109419
      notification_extra="((ActionMatches{'Microsoft.Authorization/roleAssignments/write'} AND ((@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$sender} AND @Request[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$publisher}) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$receiver} AND @Request[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$worker,$publisher}) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$owner} AND @Request[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$scaler}))) OR (ActionMatches{'Microsoft.Authorization/roleAssignments/delete'} AND ((@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$sender} AND @Resource[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$publisher}) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$receiver} AND @Resource[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$worker,$publisher}) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$owner} AND @Resource[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$scaler}))))"
      previous_with_notifications="($old_condition) OR ($notification_extra)"
      current_with_notifications="($condition) OR ($notification_extra)"
      upgraded_notifications="($previous_with_notifications) OR ($ai_extra)"
      if jq -e --arg a "$current_with_notifications" --arg b "$upgraded_notifications" '
        (.[0].condition // "" | gsub("\\s"; "") | ascii_downcase) as $actual |
        .[0].conditionVersion == "2.0" and
        ($actual == ($a | gsub("\\s"; "") | ascii_downcase) or $actual == ($b | gsub("\\s"; "") | ascii_downcase))
      ' <<< "$matching_admin" >/dev/null; then
        echo "The expected group-scoped role-assignment condition is already present."
        exit 0
      elif jq -e --arg expected "$previous_with_notifications" '
        (.[0].condition // "" | gsub("\\s"; "") | ascii_downcase) ==
          ($expected | gsub("\\s"; "") | ascii_downcase) and .[0].conditionVersion == "2.0"
      ' <<< "$matching_admin" >/dev/null; then
        condition="$upgraded_notifications"
        update_existing=true
      else
        existing_condition="$(jq -er '.[0] | select(.conditionVersion == "2.0") |
          .condition | select(type == "string" and length > 0)' <<< "$matching_admin")" || {
          echo "The existing administrator assignment is not conditioned with version 2.0; it was not changed." >&2
          exit 1
        }
        # An operator-reviewed extension already ends with the Document Intelligence grants.
        if jq -en --arg existing "$existing_condition" --arg extra "$ai_extra" '
          ($existing | gsub("\\s"; "") | ascii_downcase) |
          endswith((")OR(" + $extra + ")") | gsub("\\s"; "") | ascii_downcase)
        ' >/dev/null; then
          echo "The Document Intelligence extension is already present; the condition was not modified."
          exit 0
        fi
        echo "The existing group-scoped condition is not a recognized setup format."
        echo "It will be preserved exactly, not replaced or narrowed. Review it with an Azure role administrator:"
        printf 'Existing condition: %s\n' "$existing_condition"
        echo "The additional permission allows only the displayed Document Intelligence role and principal pairs."
        printf 'Additional condition: %s\n' "$ai_extra"
        read -r -p "Preserve this existing condition and proceed to review the update? Type preserve: " confirm
        if [[ "$confirm" != preserve ]]; then
          echo "Setup cancelled; the existing assignment was not changed." >&2
          exit 1
        fi
        condition="($existing_condition) OR ($ai_extra)"
        update_existing=true
      fi
    fi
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
echo "It preserves the existing role/principal matrix and adds only the three Document Intelligence role grants; inspect the condition before approval."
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

# Create or upgrade only the known prior condition after administrator confirmation.
if [[ "$update_existing" == true ]]; then
  current="$(az role assignment list --assignee-object-id "$github_principal" --scope "$group_id" --output json)"
  if ! jq -e --argjson before "$(jq '.[0]' <<< "$matching_admin")" '
    [.[] | select(.id == $before.id and .principalId == $before.principalId and
      .scope == $before.scope and .roleDefinitionId == $before.roleDefinitionId and
      .condition == $before.condition and .conditionVersion == $before.conditionVersion and
      .description == $before.description)] | length == 1
  ' <<< "$current" >/dev/null; then
    echo "The existing role assignment changed during confirmation; no update was made." >&2
    exit 1
  fi
  assignment_update="$(jq -c --arg condition "$condition" '.[0] | .condition = $condition | .conditionVersion = "2.0"' <<< "$matching_admin")"
  az role assignment update --role-assignment "$assignment_update" --output none
else
  az role assignment create \
    --assignee-object-id "$github_principal" \
    --assignee-principal-type ServicePrincipal \
    --role "$admin_role" \
    --scope "$group_id" \
    --condition "$condition" \
    --condition-version 2.0 \
    --output none
fi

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
