#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail
# Preview and optionally apply the reviewed, additive-only infrastructure scaffold.
# Apply requires a successful preview artifact from the same commit and target.
# Perform the next required step in reviewed infrastructure change workflow.
cd "$(dirname "$0")/../.."

# Fail fast when required configuration is unavailable for reviewed infrastructure change workflow.
: "${AZURE_SUBSCRIPTION_ID:?Missing AZURE_SUBSCRIPTION_ID}"
# Fail fast when required configuration is unavailable for reviewed infrastructure change workflow.
: "${AZURE_RESOURCE_GROUP:?Missing AZURE_RESOURCE_GROUP}"
# Fail fast when required configuration is unavailable for reviewed infrastructure change workflow.
: "${GITHUB_REPOSITORY:?Missing GITHUB_REPOSITORY}"
# Fail fast when required configuration is unavailable for reviewed infrastructure change workflow.
: "${GITHUB_SHA:?Missing GITHUB_SHA}"
# Fail fast when required configuration is unavailable for reviewed infrastructure change workflow.
: "${INFRA_ACTION:?Missing INFRA_ACTION}"
# Fail fast when required configuration is unavailable for reviewed infrastructure change workflow.
: "${INFRA_RESULT:?Missing INFRA_RESULT}"

# Gate reviewed infrastructure change workflow on the prerequisite expressed in this condition.
if [[ ! "$GITHUB_SHA" =~ ^[0-9a-f]{40}$ ||
      # Perform the next required step in reviewed infrastructure change workflow.
      ! "$GITHUB_REPOSITORY" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
  # Provide the operator with status or guidance for reviewed infrastructure change workflow.
  echo "Invalid repository or commit." >&2
  # Stop reviewed infrastructure change workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Confirm Azure CLI is using the subscription configured for this deployment.
if [[ "$(az account show --query id --output tsv)" != "$AZURE_SUBSCRIPTION_ID" ]]; then
  # Provide the operator with status or guidance for reviewed infrastructure change workflow.
  echo "Selected Azure subscription does not match the configured subscription." >&2
  # Stop reviewed infrastructure change workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Gate reviewed infrastructure change workflow on the prerequisite expressed in this condition.
if [[ "$(az group exists --name "$AZURE_RESOURCE_GROUP" --output tsv)" != true ]]; then
  # Provide the operator with status or guidance for reviewed infrastructure change workflow.
  echo "The prototype resource group does not exist." >&2
  # Stop reviewed infrastructure change workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Keep generated ARM templates and preview artifacts outside the repository.
# Capture the isolated working directory for temporary deployment artifacts for subsequent reviewed infrastructure change workflow steps.
work="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-infra.XXXXXXXX")"
# Coordinate a required shell operation in reviewed infrastructure change workflow.
trap 'rm -f -- "$work/template.json" "$work/changes.json" "$work/infra-preview.json"; rmdir "$work"' EXIT
# Limit this pathway to one template without nested deployments or modules.
# Apply or configure the Azure state needed for reviewed infrastructure change workflow.
az bicep build --file infra/changes.bicep --stdout > "$work/template.json"
# Gate reviewed infrastructure change workflow on the prerequisite expressed in this condition.
if ! jq -e '
  (.resources | type == "array") and
  ([.. | objects | select((.type? // "" | ascii_downcase) == "microsoft.resources/deployments")] | length == 0)
' "$work/template.json" >/dev/null; then
  # Provide the operator with status or guidance for reviewed infrastructure change workflow.
  echo "The change template must not contain nested deployments or modules." >&2
  # Stop reviewed infrastructure change workflow when the current validation or operation cannot safely continue.
  exit 1
fi

# Preview changes first and reject incomplete or diagnostic-bearing what-if output.
# Apply or configure the Azure state needed for reviewed infrastructure change workflow.
az deployment group what-if --name mortgage-change-preview \
  --resource-group "$AZURE_RESOURCE_GROUP" --mode Incremental \
  --template-file "$work/template.json" --parameters "releaseCommit=$GITHUB_SHA" \
  --no-pretty-print --output json |
  # Extract or validate structured deployment state for reviewed infrastructure change workflow.
  jq -ceS '
    if (.changes | type) != "array" then error("Missing what-if changes")
    elif ((.diagnostics // []) | length) != 0 then error("What-if reported diagnostics; inspect them in Azure before applying")
    elif (.nextLink // "") != "" or .error != null then error("What-if returned an incomplete or failed result")
    elif .status != null and .status != "Succeeded" then error("What-if did not succeed")
    else
     .changes | sort_by(.resourceId) end
  ' > "$work/changes.json"
# Gate reviewed infrastructure change workflow on the prerequisite expressed in this condition.
if ! jq -e '
  type == "array" and all(.[];
    (.resourceId | type == "string" and length > 0) and
    (.changeType == "Create" or .changeType == "Ignore"))
' "$work/changes.json" >/dev/null; then
  # Provide the operator with status or guidance for reviewed infrastructure change workflow.
  echo "Preview includes existing or indeterminate resources; only new resources are allowed. Review the template and Azure what-if." >&2
  # Stop reviewed infrastructure change workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Hash the exact preview and template so apply can detect drift after review.
# Provide the operator with status or guidance for reviewed infrastructure change workflow.
echo "Preview resource IDs and change types (review the committed template for full properties):"
# Extract or validate structured deployment state for reviewed infrastructure change workflow.
jq '[.[] | select(.changeType != "Ignore") | {resourceId, changeType}]' "$work/changes.json"
# Capture the validated changes hash for subsequent reviewed infrastructure change workflow steps.
changes_hash="$(sha256sum "$work/changes.json" | cut -d ' ' -f1)"
# Capture the validated template hash for subsequent reviewed infrastructure change workflow steps.
template_hash="$(sha256sum "$work/template.json" | cut -d ' ' -f1)"

case "$INFRA_ACTION" in
  # Handle this input or result as a distinct branch of the workflow.
  preview)
    # Persist a compact review marker for the workflow artifact.
    # Extract or validate structured deployment state for reviewed infrastructure change workflow.
    jq -n --arg commit "$GITHUB_SHA" --arg subscription "$AZURE_SUBSCRIPTION_ID" \
      --arg group "$AZURE_RESOURCE_GROUP" --arg changes "$changes_hash" \
      --arg template "$template_hash" \
      '{commit: $commit, subscription: $subscription, resourceGroup: $group, changesHash: $changes, templateHash: $template}' \
      > "$INFRA_RESULT"
    ;;
  # Handle this input or result as a distinct branch of the workflow.
  apply)
    # Verify the reviewed workflow artifact still matches the current template and preview.
    # Gate reviewed infrastructure change workflow on the prerequisite expressed in this condition.
    if [[ ! "${PREVIEW_RUN_ID:-}" =~ ^[0-9]+$ ]]; then
      # Provide the operator with status or guidance for reviewed infrastructure change workflow.
      echo "Provide a successful preview workflow run ID." >&2
      # Stop reviewed infrastructure change workflow when the current validation or operation cannot safely continue.
      exit 1
    fi
    # Capture the validated run for subsequent reviewed infrastructure change workflow steps.
    run="$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$PREVIEW_RUN_ID")"
    # Gate reviewed infrastructure change workflow on the prerequisite expressed in this condition.
    if ! jq -e --arg commit "$GITHUB_SHA" '
      .path == ".github/workflows/prototype-infrastructure.yml" and
      .event == "workflow_dispatch" and .head_branch == "main" and
      .head_sha == $commit and .status == "completed" and .conclusion == "success" and
      (.run_attempt | type == "number" and . >= 1)
    ' <<< "$run" >/dev/null; then
      # Provide the operator with status or guidance for reviewed infrastructure change workflow.
      echo "The preview run must have succeeded on the current main commit." >&2
      # Stop reviewed infrastructure change workflow when the current validation or operation cannot safely continue.
      exit 1
    fi
    # Capture the validated attempt for subsequent reviewed infrastructure change workflow steps.
    attempt="$(jq -er '.run_attempt' <<< "$run")"
    # Apply or configure the GitHub state needed for reviewed infrastructure change workflow.
    gh run download "$PREVIEW_RUN_ID" --repo "$GITHUB_REPOSITORY" \
      --name "infra-preview-$attempt" --dir "$work"
    # Confirm Azure CLI is using the subscription configured for this deployment.
    if ! jq -e --arg commit "$GITHUB_SHA" --arg subscription "$AZURE_SUBSCRIPTION_ID" \
      --arg group "$AZURE_RESOURCE_GROUP" --arg changes "$changes_hash" --arg template "$template_hash" '
      .commit == $commit and .subscription == $subscription and .resourceGroup == $group and
      .changesHash == $changes and .templateHash == $template
    ' "$work/infra-preview.json" >/dev/null; then
      echo "The template or Azure preview changed since review; run and review a new preview." >&2
      # Stop reviewed infrastructure change workflow when the current validation or operation cannot safely continue.
      exit 1
    fi
    # Apply or configure the Azure state needed for reviewed infrastructure change workflow.
    az deployment group create --name mortgage-reviewed-change \
      --resource-group "$AZURE_RESOURCE_GROUP" --mode Incremental \
      --template-file "$work/template.json" --parameters "releaseCommit=$GITHUB_SHA" --output none
    # Provide the operator with status or guidance for reviewed infrastructure change workflow.
    echo "Incremental infrastructure deployment completed."
    ;;
  # Handle this input or result as a distinct branch of the workflow.
  *)
    # Give the operator the status needed to understand this branch.
    echo "Unknown infrastructure action." >&2;
      # Stop or report failure to the caller before later deployment steps run.
      exit 1 ;;
esac
