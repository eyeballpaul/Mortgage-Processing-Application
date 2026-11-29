#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail

# Restore deployment permissions and stack ownership after fresh setup or recovery.
# Requires the selected group, deployment app client ID and stable fingerprint key.
# Perform the next required step in final prototype setup permissions.
cd "$(dirname "$0")/../.."

# Fail fast when required configuration is unavailable for final prototype setup permissions.
: "${AZURE_RESOURCE_GROUP:?Set AZURE_RESOURCE_GROUP to the dedicated prototype resource group}"
# Fail fast when required configuration is unavailable for final prototype setup permissions.
: "${AZURE_CLIENT_ID:?Set AZURE_CLIENT_ID to the GitHub deployment application client ID}"
# Fail fast when required configuration is unavailable for final prototype setup permissions.
: "${DEPLOYMENT_FINGERPRINT_KEY:?Set DEPLOYMENT_FINGERPRINT_KEY to the stable 32-byte key}"

# Restore the constrained group role-assignment permission after a fresh group was created.
# Perform the next required step in final prototype setup permissions.
bash infra/setup-deployment-permissions.sh

# Add the notification worker and scaler principals to the existing restricted assignment.
# Perform the next required step in final prototype setup permissions.
bash infra/setup-notification-permissions.sh

# Adopt the freshly deployed foundation and app resources into deployment stacks.
# Perform the next required step in final prototype setup permissions.
bash infra/deployment/initialize-stacks.sh

# Provide the operator with status or guidance for final prototype setup permissions.
echo "Prototype Azure permissions and deployment-stack ownership are ready."
