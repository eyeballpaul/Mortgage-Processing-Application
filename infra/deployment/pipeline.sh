#!/usr/bin/env bash

# Call directly under set -e; testing this function in a conditional disables
# Bash's failure handling inside the stage functions.
run_deployment_pipeline() {
  local pipeline_mode="$1" pipeline_registry="$2"
  case "$pipeline_mode" in
    create|reconcile) ;;
    *) echo "Invalid deployment pipeline mode: $pipeline_mode" >&2; return 1 ;;
  esac

  echo "Stage 1/5: reconcile foundation and prerequisites."
  deployment_foundation
  echo "Stage 2/5: plan and build images."
  deployment_prepare_images
  if [[ "$pipeline_mode" == create && "${CREATE_IMMUTABLE_IMAGES:-false}" == true ]]; then
    AZURE_CONTAINER_REGISTRY="$pipeline_registry" BUILD_ALL=true bash infra/deployment/build-images.sh
  elif [[ "$pipeline_mode" == create ]]; then
    AZURE_CONTAINER_REGISTRY="$pipeline_registry" bash infra/deployment/build-images.sh --all-latest
  else
    AZURE_CONTAINER_REGISTRY="$pipeline_registry" bash infra/deployment/build-images.sh
  fi
  deployment_verify_images
  echo "Stage 3/5: verify database bootstrap."
  deployment_bootstrap
  echo "Stage 4/5: deploy application changes."
  deployment_apps
  echo "Stage 5/5: finalize and verify public endpoints."
  deployment_finish
}
