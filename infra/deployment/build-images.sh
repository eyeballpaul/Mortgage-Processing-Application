#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail
# Build all latest-tagged images for creation, or selected immutable images for release.
# Perform the next required step in container image build process.
cd "$(dirname "$0")/../.."
# Load shared helpers used by container image build process.
source infra/deployment/services.sh

: "${AZURE_CONTAINER_REGISTRY:?Missing AZURE_CONTAINER_REGISTRY}"
case "$#:${1:-}" in
  0:) policy=verified; services=("${app_services[@]}" "${job_services[@]}") ;;
  1:--all-latest) policy=all-latest; services=("${job_services[@]}" "${app_services[@]}") ;;
  *) echo "Usage: build-images.sh [--all-latest]" >&2; exit 1 ;;
esac

if [[ "$policy" == verified ]]; then
if [[ -n "${BUILD_TARGET:-}" && "$BUILD_TARGET" != all ]]; then
  case "$BUILD_TARGET" in
    products-api|eligibility-api|mortgage-api|mortgages-web|staff-web|notifications-worker|outbox-publisher)
      services=("$BUILD_TARGET") ;;
    *) echo "Invalid individual image target." >&2; exit 1 ;;
  esac
fi
# Fail fast when required configuration is unavailable for container image build process.
: "${AZURE_RESOURCE_GROUP:?Missing AZURE_RESOURCE_GROUP}"
# Fail fast when required configuration is unavailable for container image build process.
: "${GITHUB_SHA:?Missing GITHUB_SHA}"
# Fail fast when required configuration is unavailable for container image build process.
: "${RELEASE_MANIFEST:?Missing RELEASE_MANIFEST}"

# Reject abbreviated or malformed commit identifiers before image tagging.
# Gate container image build process on the prerequisite expressed in this condition.
if [[ ! "$GITHUB_SHA" =~ ^[0-9a-f]{40}$ ]]; then
  # Provide the operator with status or guidance for container image build process.
  echo "Expected a full Git commit SHA." >&2
  # Stop container image build process when the current validation or operation cannot safely continue.
  exit 1
fi

# Skip image work when this prototype has no persistent Azure resources.
# Gate container image build process on the prerequisite expressed in this condition.
if [[ "$(az group exists --name "$AZURE_RESOURCE_GROUP" --output tsv)" != true ]]; then
  # Provide the operator with status or guidance for container image build process.
  echo "Prototype resource group is absent; image builds are skipped."
  # Stop container image build process when the current validation or operation cannot safely continue.
  exit 0
fi
# Capture the validated registries for subsequent container image build process steps.
registries="$(az resource list --resource-group "$AZURE_RESOURCE_GROUP" \
  --resource-type Microsoft.ContainerRegistry/registries --name "$AZURE_CONTAINER_REGISTRY" --output json)"
# Gate container image build process on the prerequisite expressed in this condition.
if ! jq -e 'type == "array" and length <= 1' <<< "$registries" >/dev/null; then
  # Provide the operator with status or guidance for container image build process.
  echo "Invalid registry listing." >&2
  # Stop container image build process when the current validation or operation cannot safely continue.
  exit 1
fi
# Gate container image build process on the prerequisite expressed in this condition.
if jq -e 'length == 0' <<< "$registries" >/dev/null; then
  # Provide the operator with status or guidance for container image build process.
  echo "Prototype registry is absent; image builds are skipped."
  # Stop container image build process when the current validation or operation cannot safely continue.
  exit 0
fi
fi

# Walk the shared service inventory, using a reviewed plan when supplied and
# otherwise deriving changed projects from the Git base commit.
# Capture the validated images for subsequent container image build process steps.
images='{}'
# Apply the container image build process step to every item in the declared set.
for service in "${services[@]}"; do
  if [[ "$policy" == all-latest ]]; then
    echo "Building $service with the latest tag."
    build_service_image "$service" "$AZURE_CONTAINER_REGISTRY" latest
    continue
  fi
  # Capture the validated project for subsequent container image build process steps.
  project="$(service_project "$service")"
  # Capture the repository mapping for the selected service image for subsequent container image build process steps.
  image="$(service_image "$service")"
  # Capture the validated build for subsequent container image build process steps.
  build=true
  # Gate container image build process on the prerequisite expressed in this condition.
  if [[ -n "${BUILD_TARGET:-}" && "$BUILD_TARGET" != all ]]; then
    build=true
  elif [[ "${BUILD_ALL:-false}" != true && -n "${APP_PLAN:-}" && -f "$APP_PLAN" ]]; then
    # Gate container image build process on the prerequisite expressed in this condition.
    if [[ "$service" == database-bootstrap ]]; then
      # Capture the validated build for subsequent container image build process steps.
      build="$(jq -er '.bootstrapBuild | tostring' "$APP_PLAN")"
    # Handle the fallback path when the preceding prerequisite did not pass.
    else
      # Capture the validated build for subsequent container image build process steps.
      build="$(jq -r --arg service "$service" \
        '[.targets[] | select(.service == $service) | .status] | if length == 1 and (.[0] == "deploy" or .[0] == "missing" or .[0] == "unchanged") then
          .[0] != "unchanged" else error("Invalid plan target") end' "$APP_PLAN")"
    fi
  # Gate container image build process on the prerequisite expressed in this condition.
  elif [[ "${BUILD_ALL:-false}" != true && "${BASE_SHA:-}" =~ ^[0-9a-f]{40}$ ]] &&
     # Inspect source history or changes that determine container image build process.
     git merge-base --is-ancestor "$BASE_SHA" "$GITHUB_SHA"; then
    # Capture the validated build for subsequent container image build process steps.
    build="$(python3 infra/deployment/affected.py \
      --project "$project/$project.csproj" --base "$BASE_SHA" --head "$GITHUB_SHA")"
  fi
  # Gate container image build process on the prerequisite expressed in this condition.
  if [[ "$build" == false ]]; then
    # Provide the operator with status or guidance for container image build process.
    echo "No build required for $service."
    # Perform the next required step in container image build process.
    continue
  fi
  # Gate container image build process on the prerequisite expressed in this condition.
  if [[ "$build" != true ]]; then
    # Provide the operator with status or guidance for container image build process.
    echo "Invalid change detection result for $service." >&2
    # Stop container image build process when the current validation or operation cannot safely continue.
    exit 1
  fi
  # ACR builds from source in Azure and returns the digest to pin deployments.
  # Provide the operator with status or guidance for container image build process.
  echo "Building $service for commit $GITHUB_SHA."
  # Apply or configure the Azure state needed for container image build process.
  build_service_image "$service" "$AZURE_CONTAINER_REGISTRY" "$GITHUB_SHA" --output none
  # Capture the validated digest for subsequent container image build process steps.
  digest="$(az acr repository show --name "$AZURE_CONTAINER_REGISTRY" \
    --image "$image:$GITHUB_SHA" --query digest --output tsv)"
  # Gate container image build process on the prerequisite expressed in this condition.
  if [[ ! "$digest" =~ ^sha256:[0-9a-f]{64}$ ]]; then
    # Provide the operator with status or guidance for container image build process.
    echo "Registry did not return a valid image digest for $service." >&2
    # Stop container image build process when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Capture the validated images for subsequent container image build process steps.
  images="$(jq -cn --argjson images "$images" --arg service "$service" \
    --arg image "$image" --arg digest "$digest" \
    '$images + {($service): {repository: $image, digest: $digest}}')"
done
if [[ "$policy" == verified ]]; then
# Save only verified image repositories and digests for downstream release steps.
# Extract or validate structured deployment state for container image build process.
jq -n --arg commit "$GITHUB_SHA" --arg registry "$AZURE_CONTAINER_REGISTRY" \
  --argjson images "$images" '{commit: $commit, registry: $registry, images: $images}' > "$RELEASE_MANIFEST"
# Provide the operator with status or guidance for container image build process.
echo "Built image digests recorded for this successful test run."
fi
