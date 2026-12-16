#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail

# Remove only the Mortgage API's legacy receive role from the notification queue.
# Refuse broader receiver/owner access and verify the removal after Azure propagation.
# Capture the validated principal for subsequent guarded legacy receiver cleanup steps.
principal="${1:?Missing mortgage identity principal ID}"
# Capture the validated queue for subsequent guarded legacy receiver cleanup steps.
queue="${2:?Missing notification queue ID}"
# Capture the validated receiver for subsequent guarded legacy receiver cleanup steps.
receiver=4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0
# Capture the validated owner for subsequent guarded legacy receiver cleanup steps.
owner=090c5cfd-751d-490a-894a-3ce6f1109419
# Gate guarded legacy receiver cleanup on the prerequisite expressed in this condition.
if [[ ! "$principal" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ || ! "$queue" =~ ^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft.ServiceBus/namespaces/[^/]+/queues/(queue-)?submission-notifications$ ]]; then
  # Provide the operator with status or guidance for guarded legacy receiver cleanup.
  echo "Invalid mortgage identity or notification queue; refusing role cleanup." >&2
  # Stop guarded legacy receiver cleanup when the current validation or operation cannot safely continue.
  exit 1
fi

# Include inherited grants in the safety check, even though only direct queue grants are removed.
# Define a reusable operation for guarded legacy receiver cleanup.
list_assignments() {
  # Read or verify the Azure state needed for guarded legacy receiver cleanup.
  az role assignment list --assignee-object-id "$principal" --scope "$queue" \
    --include-inherited --output json
}

# Capture the validated assignments for subsequent guarded legacy receiver cleanup steps.
assignments="$(list_assignments)"
# Gate guarded legacy receiver cleanup on the prerequisite expressed in this condition.
if ! jq -e 'type == "array" and all(.[];
  (.id | type == "string") and (.scope | type == "string") and
  (.principalId | type == "string") and (.roleDefinitionId | type == "string"))' <<< "$assignments" >/dev/null; then
  # Provide the operator with status or guidance for guarded legacy receiver cleanup.
  echo "Invalid role-assignment listing; refusing notification cutover." >&2
  # Stop guarded legacy receiver cleanup when the current validation or operation cannot safely continue.
  exit 1
fi
# Gate guarded legacy receiver cleanup on the prerequisite expressed in this condition.
if jq -e --arg principal "$principal" --arg queue "$queue" --arg receiver "$receiver" --arg owner "$owner" '
  any(.[];
    (.principalId | ascii_downcase) == ($principal | ascii_downcase) and
    ((.roleDefinitionId | ascii_downcase | endswith("/" + $owner)) or
     ((.roleDefinitionId | ascii_downcase | endswith("/" + $receiver)) and
      (.scope | ascii_downcase) != ($queue | ascii_downcase))))
' <<< "$assignments" >/dev/null; then
  # Provide the operator with status or guidance for guarded legacy receiver cleanup.
  echo "Mortgage identity has broader inherited Service Bus receive/owner access. Review and remove it before cutover." >&2
  # Stop guarded legacy receiver cleanup when the current validation or operation cannot safely continue.
  exit 1
fi

# Delete only the exact, direct receiver assignment at the supplied queue scope.
# Retry the guarded legacy receiver cleanup check until the remote or local state is ready.
while IFS= read -r assignment; do
  # Gate guarded legacy receiver cleanup on the prerequisite expressed in this condition.
  if ! jq -en --arg id "$assignment" --arg prefix "$queue/providers/Microsoft.Authorization/roleAssignments/" '
    ($id | ascii_downcase) as $actual |
    ($prefix | ascii_downcase) as $expected |
    ($actual | startswith($expected)) and
    ($actual | ltrimstr($expected) | test("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$"))
  ' >/dev/null; then
    # Provide the operator with status or guidance for guarded legacy receiver cleanup.
    echo "Unexpected legacy role-assignment ID; refusing to remove it." >&2
    # Stop guarded legacy receiver cleanup when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Provide the operator with status or guidance for guarded legacy receiver cleanup.
  echo "Removing the mortgage API's legacy queue receiver assignment."
  # Apply or configure the Azure state needed for guarded legacy receiver cleanup.
  az role assignment delete --ids "$assignment"
# Perform the next required step in guarded legacy receiver cleanup.
done < <(jq -r --arg principal "$principal" --arg queue "$queue" --arg receiver "$receiver" '
  .[] | select((.principalId | ascii_downcase) == ($principal | ascii_downcase) and
    (.scope | ascii_downcase) == ($queue | ascii_downcase) and
    (.roleDefinitionId | ascii_downcase | endswith("/" + $receiver))) | .id
' <<< "$assignments")

# Azure role changes can take time to appear in assignment listings.
# Apply the guarded legacy receiver cleanup step to every item in the declared set.
for ((attempt=1; attempt<=6; attempt++)); do
  # Capture the validated assignments for subsequent guarded legacy receiver cleanup steps.
  assignments="$(list_assignments)"
  # Gate guarded legacy receiver cleanup on the prerequisite expressed in this condition.
  if jq -e --arg principal "$principal" --arg receiver "$receiver" --arg owner "$owner" '
    type == "array" and all(.[];
      (.principalId | type == "string") and (.roleDefinitionId | type == "string") and
      ((.principalId | ascii_downcase) != ($principal | ascii_downcase) or
       (((.roleDefinitionId | ascii_downcase | endswith("/" + $receiver)) or
         (.roleDefinitionId | ascii_downcase | endswith("/" + $owner))) | not)))
  ' <<< "$assignments" >/dev/null; then
    # Stop guarded legacy receiver cleanup when the current validation or operation cannot safely continue.
    exit 0
  fi
  # Coordinate a required shell operation in guarded legacy receiver cleanup.
  sleep 5
done
# Provide the operator with status or guidance for guarded legacy receiver cleanup.
echo "Could not verify removal of the mortgage identity's receiver access." >&2
# Stop guarded legacy receiver cleanup when the current validation or operation cannot safely continue.
exit 1
