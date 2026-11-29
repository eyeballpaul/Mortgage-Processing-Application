#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail

# Extend the existing conditioned deployment role only for the notification identities.
# Creates missing retained identities after confirmation and preserves the existing condition.
# Fail fast when required configuration is unavailable for notification worker and publisher permissions setup.
: "${AZURE_RESOURCE_GROUP:?Set AZURE_RESOURCE_GROUP to the dedicated prototype resource group}"
# Fail fast when required configuration is unavailable for notification worker and publisher permissions setup.
: "${AZURE_CLIENT_ID:?Set AZURE_CLIENT_ID to the GitHub deployment application client ID}"

# Resolve and cross-check the deployment identity's exact group scope.
# Capture the validated subscription for subsequent notification worker and publisher permissions setup steps.
subscription="$(az account show --query id --output tsv)"
# Capture the validated group id for subsequent notification worker and publisher permissions setup steps.
group_id="$(az group show --name "$AZURE_RESOURCE_GROUP" --query id --output tsv)"
# Capture the validated github principal for subsequent notification worker and publisher permissions setup steps.
github_principal="$(az ad sp show --id "$AZURE_CLIENT_ID" --query id --output tsv)"
# Capture the canonical resource-group ID expected for the configured subscription for subsequent notification worker and publisher permissions setup steps.
expected_group="/subscriptions/$subscription/resourceGroups/$AZURE_RESOURCE_GROUP"
# Gate notification worker and publisher permissions setup on the prerequisite expressed in this condition.
if ! jq -en --arg actual "$group_id" --arg expected "$expected_group" \
  '($actual | ascii_downcase) == ($expected | ascii_downcase)' >/dev/null ||
  # Perform the next required step in notification worker and publisher permissions setup.
  [[ ! "$github_principal" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
  # Provide the operator with status or guidance for notification worker and publisher permissions setup.
  echo "The subscription, group, or deployment identity could not be verified." >&2
  # Stop notification worker and publisher permissions setup when the current validation or operation cannot safely continue.
  exit 1
fi

# Capture the validated admin role for subsequent notification worker and publisher permissions setup steps.
admin_role=f58310d9-a9f6-439a-9e8d-f62e7b41a168
# Preserve the existing conditioned role assignment; never replace or broaden an unknown condition.
# Capture the validated assignments for subsequent notification worker and publisher permissions setup steps.
assignments="$(az role assignment list --assignee-object-id "$github_principal" --scope "$group_id" --output json)"
# Capture the validated assignment for subsequent notification worker and publisher permissions setup steps.
assignment="$(jq -ce --arg principal "$github_principal" --arg group "$group_id" --arg role "$admin_role" '
  if type != "array" then error("Invalid role assignment listing") else
    [.[] | select((.principalId | ascii_downcase) == ($principal | ascii_downcase) and
      (.scope | ascii_downcase) == ($group | ascii_downcase) and
      (.roleDefinitionId | ascii_downcase | endswith("/" + $role)))] |
    if length != 1 then error("Expected exactly one group-scoped RBAC administrator assignment")
    elif (.[0].condition | type != "string" or length == 0) or .[0].conditionVersion != "2.0"
      then error("Existing assignment must already have a version 2.0 condition")
    else
     .[0] end end
' <<< "$assignments")"

# Provide the operator with status or guidance for notification permissions setup.
echo "Selected group: $group_id"
# Provide the operator with status or guidance for notification permissions setup.
echo "GitHub deployment principal: $github_principal"
# Provide the operator with status or guidance for notification permissions setup.
echo "The existing RBAC condition will be preserved and extended only for:"
# Provide the operator with status or guidance for notification permissions setup.
echo "  Azure Service Bus Data Sender -> mortgage-demo-env-outbox-publisher"
# Provide the operator with status or guidance for notification permissions setup.
echo "  Azure Service Bus Data Receiver -> mortgage-demo-env-notifications"
# Provide the operator with status or guidance for notification permissions setup.
echo "  Azure Service Bus Data Receiver -> mortgage-demo-env-outbox-publisher (wake-up queue)"
# Provide the operator with status or guidance for notification permissions setup.
echo "  Azure Service Bus Data Owner -> mortgage-demo-env-notifications-scaler"
# Provide the operator with status or guidance for notification permissions setup.
echo "Data Owner is broad within a Service Bus namespace; review the setup guide before continuing."
# Collect the input required to continue notification permissions setup.
read -r -p "Create the three retained identities if needed and update this condition? Type yes: " confirm
# Gate notification permissions setup on the prerequisite being checked here.
if [[ "$confirm" != yes ]]; then
  # Provide the operator with status or guidance for notification permissions setup.
  echo "Setup cancelled."
  # Stop notification permissions setup when the current validation or operation cannot safely continue.
  exit 1
fi

# Create only the two named identities if missing; reject ambiguous results.
identities="$(az identity list --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
# Gate notification permissions setup on the prerequisite being checked here.
if ! jq -e 'type == "array"' <<< "$identities" >/dev/null; then
  # Provide the operator with status or guidance for notification permissions setup.
  echo "Invalid managed identity listing." >&2
  # Stop notification permissions setup when the current validation or operation cannot safely continue.
  exit 1
fi
# Apply the notification permissions setup step to each item in this declared set.
for name in mortgage-demo-env-outbox-publisher mortgage-demo-env-notifications mortgage-demo-env-notifications-scaler; do
  # Record state needed by subsequent steps in notification permissions setup.
  count="$(jq --arg name "$name" '[.[] | select(.name == $name)] | length' <<< "$identities")"
  # Gate notification permissions setup on the prerequisite being checked here.
  if [[ "$count" == 0 ]]; then
    # Use the Azure or GitHub result required by notification permissions setup.
    az identity create --name "$name" --resource-group "$AZURE_RESOURCE_GROUP" --output none
  # Gate notification permissions setup on the prerequisite being checked here.
  elif [[ "$count" != 1 ]]; then
    # Provide the operator with status or guidance for notification permissions setup.
    echo "Managed identity name $name is ambiguous." >&2
    # Stop notification permissions setup when the current validation or operation cannot safely continue.
    exit 1
  fi
done
# Record state needed by subsequent steps in notification permissions setup.
worker="$(az identity show --name mortgage-demo-env-notifications --resource-group "$AZURE_RESOURCE_GROUP" --query principalId --output tsv)"
# Record state needed by subsequent steps in notification permissions setup.
scaler="$(az identity show --name mortgage-demo-env-notifications-scaler --resource-group "$AZURE_RESOURCE_GROUP" --query principalId --output tsv)"
# Record state needed by subsequent steps in notification permissions setup.
publisher="$(az identity show --name mortgage-demo-env-outbox-publisher --resource-group "$AZURE_RESOURCE_GROUP" --query principalId --output tsv)"
# Apply the notification permissions setup step to each item in this declared set.
for principal in "$worker" "$scaler" "$publisher"; do
  # Gate notification permissions setup on the prerequisite being checked here.
  if [[ ! "$principal" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
    # Provide the operator with status or guidance for notification permissions setup.
    echo "A notification identity has an invalid principal ID." >&2
    # Stop notification permissions setup when the current validation or operation cannot safely continue.
    exit 1
  fi
done
# Gate notification permissions setup on the prerequisite being checked here.
if [[ "$worker" == "$scaler" || "$worker" == "$publisher" || "$scaler" == "$publisher" ||
      # Perform the next required step in notification permissions setup.
      "$worker" == "$github_principal" || "$scaler" == "$github_principal" || "$publisher" == "$github_principal" ]]; then
  # Provide the operator with status or guidance for notification permissions setup.
  echo "Notification and deployment principals must be distinct." >&2
  # Stop notification permissions setup when the current validation or operation cannot safely continue.
  exit 1
fi

# Record state needed by subsequent steps in notification permissions setup.
receiver=4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0
# Record state needed by subsequent steps in notification permissions setup.
sender=69a216fc-b8fb-44d8-bc22-1f3c2cd27a39
# Record state needed by subsequent steps in notification permissions setup.
owner=090c5cfd-751d-490a-894a-3ce6f1109419
# Add only the publisher, worker and scaler assignments to the reviewed condition.
extra="((ActionMatches{'Microsoft.Authorization/roleAssignments/write'} AND ((@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$sender} AND @Request[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$publisher}) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$receiver} AND @Request[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$worker,$publisher}) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$owner} AND @Request[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$scaler}))) OR (ActionMatches{'Microsoft.Authorization/roleAssignments/delete'} AND ((@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$sender} AND @Resource[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$publisher}) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$receiver} AND @Resource[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$worker,$publisher}) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$owner} AND @Resource[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$scaler}))))"
# Record state needed by subsequent steps in notification permissions setup.
old_condition="$(jq -er '.condition' <<< "$assignment")"
# Gate notification permissions setup on the prerequisite being checked here.
if jq -en --arg old "$old_condition" --arg extra "$extra" '
  ($old | gsub("\\s"; "") | ascii_downcase) |
  contains($extra | gsub("\\s"; "") | ascii_downcase)
' >/dev/null; then
  # Provide the operator with status or guidance for notification permissions setup.
  echo "The notification permission extension is already present."
  # Stop notification permissions setup when the current validation or operation cannot safely continue.
  exit 0
fi
# Record state needed by subsequent steps in notification permissions setup.
condition="($old_condition) OR ($extra)"
# Record state needed by subsequent steps in notification permissions setup.
assignment_id="$(jq -er '.id | select(type == "string" and length > 0)' <<< "$assignment")"
# Record state needed by subsequent steps in notification permissions setup.
current="$(az role assignment list --assignee-object-id "$github_principal" --scope "$group_id" --output json)"
# Gate notification permissions setup on the prerequisite being checked here.
if ! jq -e --argjson before "$assignment" '
  [.[] | select(.id == $before.id)] |
  length == 1 and .[0].principalId == $before.principalId and
  .[0].scope == $before.scope and .[0].roleDefinitionId == $before.roleDefinitionId and
  .[0].condition == $before.condition and .[0].conditionVersion == $before.conditionVersion and
  .[0].description == $before.description
' <<< "$current" >/dev/null; then
  # Provide the operator with status or guidance for notification permissions setup.
  echo "The existing role assignment changed during setup; inspect it before retrying." >&2
  # Stop notification permissions setup when the current validation or operation cannot safely continue.
  exit 1
fi
# Update from a private file to avoid losing the existing role-assignment fields.
parameter_file="$(mktemp "${TMPDIR:-/tmp}/mortgage-rbac.XXXXXXXX")"
# Perform the next required step in notification permissions setup.
trap 'rm -f -- "$parameter_file"' EXIT
# Perform the next required step in notification permissions setup.
chmod 600 "$parameter_file"
# Extract or validate structured state required by notification permissions setup.
jq --arg condition "$condition" '.condition = $condition' <<< "$assignment" > "$parameter_file"
# Update the existing assignment (rather than creating a parallel broader grant) and verify it.
az role assignment update --role-assignment "$parameter_file" --output none
# Record state needed by subsequent steps in notification permissions setup.
updated="$(az role assignment list --assignee-object-id "$github_principal" --scope "$group_id" --output json)"
# Gate notification permissions setup on the prerequisite being checked here.
if ! jq -e --arg id "$assignment_id" --arg condition "$condition" '
  any(.[]; .id == $id and
    (.condition | gsub("\\s"; "") | ascii_downcase) == ($condition | gsub("\\s"; "") | ascii_downcase) and
    .conditionVersion == "2.0")
' <<< "$updated" >/dev/null; then
  # Provide the operator with status or guidance for notification permissions setup.
  echo "The updated role condition could not be verified; inspect it in Azure before deploying." >&2
  # Stop notification permissions setup when the current validation or operation cannot safely continue.
  exit 1
fi
# Provide the operator with status or guidance for notification permissions setup.
echo "Outbox publisher and notification identities and restricted deployment permissions are ready."
# Provide the operator with status or guidance for notification permissions setup.
echo "Review other role assignments separately; existing permissions were not narrowed."
