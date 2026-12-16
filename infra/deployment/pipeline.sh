#!/usr/bin/env bash

# Call directly under set -e; testing this function in a conditional disables
# Bash's failure handling inside the stage functions.
run_deployment_pipeline() {
  local pipeline_mode="$1" pipeline_registry="$2"
  case "$pipeline_mode" in
    create|reconcile) ;;
    *) echo "Invalid deployment pipeline mode: $pipeline_mode" >&2; return 1 ;;
  esac

  deployment_foundation
  deployment_prepare_images
  if [[ "$pipeline_mode" == create ]]; then
    AZURE_CONTAINER_REGISTRY="$pipeline_registry" bash infra/deployment/build-images.sh --all-latest
  else
    AZURE_CONTAINER_REGISTRY="$pipeline_registry" bash infra/deployment/build-images.sh
  fi
  deployment_verify_images
  deployment_bootstrap
  deployment_apps
  deployment_finish
}
