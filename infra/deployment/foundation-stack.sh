#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail
# A migration marker is accepted only when it matches the exact foundation inputs.
# Perform the next required step in owned foundation deployment stack.
cd "$(dirname "$0")/../.."

# Fail fast when required configuration is unavailable for owned foundation deployment stack.
: "${AZURE_SUBSCRIPTION_ID:?Missing AZURE_SUBSCRIPTION_ID}"
# Fail fast when required configuration is unavailable for owned foundation deployment stack.
: "${AZURE_RESOURCE_GROUP:?Missing AZURE_RESOURCE_GROUP}"
# Fail fast when required configuration is unavailable for owned foundation deployment stack.
: "${STACK_PARAMETERS:?Missing STACK_PARAMETERS}"

# Validate an optional marker written after the database bootstrap completed.
# Capture the validated migrated sha for subsequent owned foundation deployment stack steps.
migrated_sha="${STACK_MIGRATED_SHA:-}"
# Gate owned foundation deployment stack on the prerequisite expressed in this condition.
if [[ -n "$migrated_sha" && ! "$migrated_sha" =~ ^[0-9a-f]{64}$ ]]; then
  # Provide the operator with status or guidance for owned foundation deployment stack.
  echo "STACK_MIGRATED_SHA must be a SHA-256 fingerprint." >&2
  # Stop owned foundation deployment stack when the current validation or operation cannot safely continue.
  exit 1
fi

# Ensure every stack operation is scoped to the configured subscription and group.
# Confirm Azure CLI is using the subscription configured for this deployment.
if [[ "$(az account show --query id --output tsv)" != "$AZURE_SUBSCRIPTION_ID" ]]; then
  # Provide the operator with status or guidance for owned foundation deployment stack.
  echo "Selected Azure subscription does not match the configured subscription." >&2
  # Stop owned foundation deployment stack when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the Azure resource-group ID returned by the account lookup for subsequent owned foundation deployment stack steps.
group="$(az group show --name "$AZURE_RESOURCE_GROUP" --query id --output tsv)"
# Capture the canonical resource-group ID expected for the configured subscription for subsequent owned foundation deployment stack steps.
expected_group="/subscriptions/$AZURE_SUBSCRIPTION_ID/resourceGroups/$AZURE_RESOURCE_GROUP"
# Gate owned foundation deployment stack on the prerequisite expressed in this condition.
if ! jq -en --arg group "$group" --arg expected "$expected_group" \
  '($group | ascii_downcase) == ($expected | ascii_downcase)' >/dev/null; then
  # Provide the operator with status or guidance for owned foundation deployment stack.
  echo "Resource group does not match the configured subscription." >&2
  # Stop owned foundation deployment stack when the current validation or operation cannot safely continue.
  exit 1
fi
# Gate owned foundation deployment stack on the prerequisite expressed in this condition.
if [[ ! -f "$STACK_PARAMETERS" ]] || ! jq -e '
  (.parameters.createSqlServer.value | type == "boolean") and .parameters.deployAlerts.value == true
' "$STACK_PARAMETERS" >/dev/null; then
  # Provide the operator with status or guidance for owned foundation deployment stack.
  echo "Foundation parameters must specify SQL creation and include alert ownership." >&2
  # Stop owned foundation deployment stack when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the deployment-stack name derived from the service key for subsequent owned foundation deployment stack steps.
stack=pd-foundation
# Capture the current deployment-stack inventory for subsequent owned foundation deployment stack steps.
stacks="$(az stack group list --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
# Gate owned foundation deployment stack on the prerequisite expressed in this condition.
if ! jq -e --arg name "$stack" '
  type == "array" and ([.[] | select(.name == $name)] | length <= 1)
' <<< "$stacks" >/dev/null; then
  # Provide the operator with status or guidance for owned foundation deployment stack.
  echo "Invalid or ambiguous deployment stack listing." >&2
  # Stop owned foundation deployment stack when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the whether the selected deployment stack is already present for subsequent owned foundation deployment stack steps.
exists="$(jq -r --arg name "$stack" 'any(.[]; .name == $name)' <<< "$stacks")"
# The foundation stack may own shared resources, but never per-app containers or jobs.
# Define a reusable operation for owned foundation deployment stack.
verify_stack() {
  # Extract or validate structured deployment state for owned foundation deployment stack.
  jq -e --arg name "$stack" --arg group "$group" '
    (.id | type == "string" and ascii_downcase == (($group + "/providers/Microsoft.Resources/deploymentStacks/" + $name) | ascii_downcase)) and
    .tags["pd-owner"] == "mortgage-prototype" and .tags["pd-target"] == "foundation" and
    (.resources | type == "array" and length > 0 and all(.[];
      .status == "managed" and
      (.id | type == "string" and
        (ascii_downcase | startswith(($group | ascii_downcase) + "/providers/")) and
        (ascii_downcase | contains("/providers/microsoft.app/containerapps/") | not) and
        (ascii_downcase | contains("/providers/microsoft.app/jobs/") | not))))
  ' >/dev/null
}
# Gate owned foundation deployment stack on the prerequisite expressed in this condition.
if [[ "$exists" == true ]]; then
  # Capture the current deployment-stack details for ownership validation for subsequent owned foundation deployment stack steps.
  current="$(az stack group show --resource-group "$AZURE_RESOURCE_GROUP" --name "$stack" --output json)"
  # Gate owned foundation deployment stack on the prerequisite expressed in this condition.
  if ! verify_stack <<< "$current"; then
    # Provide the operator with status or guidance for owned foundation deployment stack.
    echo "The foundation stack has unexpected ownership or resources; no changes were made." >&2
    # Stop owned foundation deployment stack when the current validation or operation cannot safely continue.
    exit 1
  fi
# Gate owned foundation deployment stack on the prerequisite expressed in this condition.
elif [[ "${ALLOW_CREATE:-false}" != true ]]; then
  # Provide the operator with status or guidance for owned foundation deployment stack.
  echo "Foundation stack ownership is not initialized; run a prototype creation action before reconciling changes." >&2
  # Stop owned foundation deployment stack when the current validation or operation cannot safely continue.
  exit 1
fi

# Build and fingerprint normalized template inputs in a private temporary directory.
# Capture the isolated working directory for temporary deployment artifacts for subsequent owned foundation deployment stack steps.
work="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-foundation.XXXXXXXX")"
# Delete generated deployment inputs when this script exits.
# Define a reusable operation for owned foundation deployment stack.
cleanup() {
  # Capture the exit status of the operation being handled for subsequent owned foundation deployment stack steps.
  local status=$?
  # Manage local files required by owned foundation deployment stack.
  rm -f -- "$work/template.json" "$work/parameters.json" || status=1
  # Manage local files required by owned foundation deployment stack.
  rmdir "$work" || status=1
  # Stop owned foundation deployment stack when the current validation or operation cannot safely continue.
  exit "$status"
}
# Coordinate a required shell operation in owned foundation deployment stack.
trap cleanup EXIT
# Apply or configure the Azure state needed for owned foundation deployment stack.
az bicep build --file infra/foundation.bicep --stdout > "$work/template.json"
# Gate owned foundation deployment stack on the prerequisite expressed in this condition.
if ! jq -e '
  (.resources | type == "array" and length > 0) and
  ([.. | objects | select(((.type? // "") | ascii_downcase) == "microsoft.app/containerapps" or
                         ((.type? // "") | ascii_downcase) == "microsoft.app/jobs")] | length == 0)
' "$work/template.json" >/dev/null; then
  # Provide the operator with status or guidance for owned foundation deployment stack.
  echo "The foundation template must not declare application containers or jobs." >&2
  # Stop owned foundation deployment stack when the current validation or operation cannot safely continue.
  exit 1
fi
# Extract or validate structured deployment state for owned foundation deployment stack.
jq -cS '.parameters' "$STACK_PARAMETERS" > "$work/parameters.json"
# The migration marker must correspond to this exact schema and foundation deployment.
# Capture the stable configuration fingerprint used to detect an unchanged stack for subsequent owned foundation deployment stack steps.
fingerprint="$(cat "$work/template.json" "$work/parameters.json" | openssl dgst -sha256 | awk '{print $NF}')"
# Gate owned foundation deployment stack on the prerequisite expressed in this condition.
if [[ -n "$migrated_sha" && "$migrated_sha" != "$fingerprint" ]]; then
  # Provide the operator with status or guidance for owned foundation deployment stack.
  echo "The migration marker must match the current foundation fingerprint." >&2
  # Stop owned foundation deployment stack when the current validation or operation cannot safely continue.
  exit 1
fi
# Do not mark an absent or concurrently changed foundation as migrated.
if [[ -n "$migrated_sha" && ( "$exists" != true ||
      "$(jq -r '.tags["pd-template-sha"] // ""' <<< "$current")" != "$migrated_sha" ) ]]; then
  # Report the changed foundation so it can be inspected before retrying.
  echo "The deployed foundation changed since bootstrap; migration state was not recorded." >&2
  # Preserve the migration marker safety boundary.
  exit 1
fi
# Gate owned foundation deployment stack on the prerequisite expressed in this condition.
if [[ "$exists" == true ]]; then
  # Capture the validated current fingerprint for subsequent owned foundation deployment stack steps.
  current_fingerprint="$(jq -r '.tags["pd-template-sha"] // ""' <<< "$current")"
  # Capture the validated current migrated sha for subsequent owned foundation deployment stack steps.
  current_migrated_sha="$(jq -r '.tags["pd-migrated-sha"] // ""' <<< "$current")"
  # Gate owned foundation deployment stack on the prerequisite expressed in this condition.
  if [[ "$current_fingerprint" == "$fingerprint" &&
        # Perform the next required step in owned foundation deployment stack.
        ( -z "$migrated_sha" || "$current_migrated_sha" == "$migrated_sha" ) ]]; then
    # Provide the operator with status or guidance for owned foundation deployment stack.
    echo "Foundation infrastructure template and parameters are unchanged."
    # Stop owned foundation deployment stack when the current validation or operation cannot safely continue.
    exit 0
  fi
fi
# Reconcile the owned shared resources; removed managed resources may be deleted.
# Provide the operator with status or guidance for owned foundation deployment stack.
echo "Applying the owned shared infrastructure. Removed managed resources and their child resources may be deleted."
# Capture the validated stack tags for subsequent owned foundation deployment stack steps.
stack_tags=("pd-owner=mortgage-prototype" "pd-target=foundation" "pd-template-sha=$fingerprint")
# Gate owned foundation deployment stack on the prerequisite expressed in this condition.
if [[ -n "$migrated_sha" ]]; then
  # Perform the next required step in owned foundation deployment stack.
  stack_tags+=("pd-migrated-sha=$migrated_sha")
fi
# Persist migration state alongside ownership only after the caller confirms migration success.
# Apply or configure the Azure state needed for owned foundation deployment stack.
az stack group create --resource-group "$AZURE_RESOURCE_GROUP" --name "$stack" \
  --template-file "$work/template.json" --parameters "@$STACK_PARAMETERS" \
  --deny-settings-mode none --action-on-unmanage deleteResources --resources-without-delete-support fail --yes \
  --tags "${stack_tags[@]}" --output none
# Capture the validated created for subsequent owned foundation deployment stack steps.
created="$(az stack group show --resource-group "$AZURE_RESOURCE_GROUP" --name "$stack" --output json)"
# Gate owned foundation deployment stack on the prerequisite expressed in this condition.
if ! verify_stack <<< "$created"; then
  # Provide the operator with status or guidance for owned foundation deployment stack.
  echo "Foundation stack ownership could not be verified after deployment; inspect Azure before retrying." >&2
  # Stop owned foundation deployment stack when the current validation or operation cannot safely continue.
  exit 1
fi
# Gate owned foundation deployment stack on the prerequisite expressed in this condition.
if [[ -n "$migrated_sha" && "$(jq -r '.tags["pd-migrated-sha"] // ""' <<< "$created")" != "$migrated_sha" ]]; then
  # Provide the operator with status or guidance for owned foundation deployment stack.
  echo "Foundation migration marker could not be verified after deployment; inspect Azure before retrying." >&2
  # Stop owned foundation deployment stack when the current validation or operation cannot safely continue.
  exit 1
fi
