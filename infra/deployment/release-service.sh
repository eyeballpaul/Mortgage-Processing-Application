#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail
# Validate a successful CI artifact and release one selected image.
# Database bootstrap is updated and run as a job; other targets update an app.
# Perform the next required step in selected service release workflow.
cd "$(dirname "$0")/../.."
# Load shared helpers used by selected service release workflow.
source infra/deployment/services.sh

# Fail fast when required configuration is unavailable for selected service release workflow.
: "${AZURE_SUBSCRIPTION_ID:?Missing AZURE_SUBSCRIPTION_ID}"
# Fail fast when required configuration is unavailable for selected service release workflow.
: "${AZURE_RESOURCE_GROUP:?Missing AZURE_RESOURCE_GROUP}"
# Fail fast when required configuration is unavailable for selected service release workflow.
: "${AZURE_CONTAINER_REGISTRY:?Missing AZURE_CONTAINER_REGISTRY}"
# Fail fast when required configuration is unavailable for selected service release workflow.
: "${GITHUB_REPOSITORY:?Missing GITHUB_REPOSITORY}"
# Fail fast when required configuration is unavailable for selected service release workflow.
: "${RELEASE_RUN_ID:?Missing RELEASE_RUN_ID}"
# Fail fast when required configuration is unavailable for selected service release workflow.
: "${RELEASE_SERVICE:?Missing RELEASE_SERVICE}"

# Validate release identifiers before using them in GitHub API calls.
# Gate selected service release workflow on the prerequisite expressed in this condition.
if [[ ! "$RELEASE_RUN_ID" =~ ^[0-9]+$ ||
      # Perform the next required step in selected service release workflow.
      ! "$GITHUB_REPOSITORY" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
  # Provide the operator with status or guidance for selected service release workflow.
  echo "Invalid repository or workflow run ID." >&2
  # Stop selected service release workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the repository mapping for the selected service image for subsequent selected service release workflow steps.
image="$(service_image "$RELEASE_SERVICE")"
# Confirm Azure CLI is using the subscription configured for this deployment.
if [[ "$(az account show --query id --output tsv)" != "$AZURE_SUBSCRIPTION_ID" ]]; then
  # Provide the operator with status or guidance for selected service release workflow.
  echo "Selected Azure subscription does not match the configured subscription." >&2
  # Stop selected service release workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Require a successful CI run from main, then bind its manifest to that run.
# Capture the validated run for subsequent selected service release workflow steps.
run="$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$RELEASE_RUN_ID")"
# Gate selected service release workflow on the prerequisite expressed in this condition.
if ! jq -e '
  .path == ".github/workflows/ci.yml" and .head_branch == "main" and
  (.event == "push" or .event == "workflow_dispatch") and
  .status == "completed" and .conclusion == "success" and
  (.head_sha | type == "string" and test("^[0-9a-f]{40}$")) and
  (.run_attempt | type == "number" and . >= 1)
' <<< "$run" >/dev/null; then
  # Provide the operator with status or guidance for selected service release workflow.
  echo "The selected run is not a successful main build-and-test run." >&2
  # Stop selected service release workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the validated commit for subsequent selected service release workflow steps.
commit="$(jq -er '.head_sha' <<< "$run")"
# Capture the validated attempt for subsequent selected service release workflow steps.
attempt="$(jq -er '.run_attempt' <<< "$run")"
# Capture the validated release dir for subsequent selected service release workflow steps.
release_dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-release.XXXXXXXX")"
# Coordinate a required shell operation in selected service release workflow.
trap 'rm -f -- "$release_dir/release-manifest.json"; rmdir "$release_dir"' EXIT
# Apply or configure the GitHub state needed for selected service release workflow.
gh run download "$RELEASE_RUN_ID" --repo "$GITHUB_REPOSITORY" \
  --name "release-manifest-$attempt" --dir "$release_dir"
# Capture the validated manifest for subsequent selected service release workflow steps.
manifest="$release_dir/release-manifest.json"
# Gate selected service release workflow on the prerequisite expressed in this condition.
if ! jq -e --arg commit "$commit" --arg registry "$AZURE_CONTAINER_REGISTRY" \
  --arg service "$RELEASE_SERVICE" --arg image "$image" '
  .commit == $commit and .registry == $registry and
  .images[$service].repository == $image and
  (.images[$service].digest | type == "string" and test("^sha256:[0-9a-f]{64}$"))
' "$manifest" >/dev/null; then
  echo "The selected run did not build this target for the configured registry." >&2
  # Stop selected service release workflow when the current validation or operation cannot safely continue.
  exit 1
fi
# Deploy the immutable digest only after verifying the selected artifact.
# Capture the validated digest for subsequent selected service release workflow steps.
digest="$(jq -er --arg service "$RELEASE_SERVICE" '.images[$service].digest' "$manifest")"
# Capture the validated RELEASE COMMIT for subsequent selected service release workflow steps.
RELEASE_COMMIT="$commit" RELEASE_DIGEST="$digest" bash infra/deployment/deploy-image.sh
