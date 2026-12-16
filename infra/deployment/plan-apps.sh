#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail
# Compare the deployed apps with the target commit and write a reviewable plan.
# Missing resources are reported, not created, so the apply step can stop safely.
# Perform the next required step in application change-detection plan.
cd "$(dirname "$0")/../.."
# Load shared helpers used by application change-detection plan.
source infra/deployment/services.sh

# Fail fast when required configuration is unavailable for application change-detection plan.
: "${AZURE_SUBSCRIPTION_ID:?Missing AZURE_SUBSCRIPTION_ID}"
# Fail fast when required configuration is unavailable for application change-detection plan.
: "${AZURE_RESOURCE_GROUP:?Missing AZURE_RESOURCE_GROUP}"
# Fail fast when required configuration is unavailable for application change-detection plan.
: "${AZURE_CONTAINER_REGISTRY:?Missing AZURE_CONTAINER_REGISTRY}"
# Fail fast when required configuration is unavailable for application change-detection plan.
: "${GITHUB_SHA:?Missing GITHUB_SHA}"
# Fail fast when required configuration is unavailable for application change-detection plan.
: "${APP_PLAN:?Missing APP_PLAN}"

# Verify the selected subscription and skip planning if the prototype or registry is absent.
# Gate application change-detection plan on the prerequisite expressed in this condition.
if [[ ! "$GITHUB_SHA" =~ ^[0-9a-f]{40}$ ||
      # Perform the next required step in application change-detection plan.
      "$(az account show --query id --output tsv)" != "$AZURE_SUBSCRIPTION_ID" ]]; then
  # Provide the operator with status or guidance for application change-detection plan.
  echo "Invalid target commit or Azure subscription." >&2
  # Stop application change-detection plan when the current validation or operation cannot safely continue.
  exit 1
fi
# Gate application change-detection plan on the prerequisite expressed in this condition.
if [[ "$(az group exists --name "$AZURE_RESOURCE_GROUP" --output tsv)" != true ]]; then
  # Provide the operator with status or guidance for application change-detection plan.
  echo "Prototype resource group is absent; the deployment plan is unavailable."
  # Stop application change-detection plan when the current validation or operation cannot safely continue.
  exit 0
fi
# Capture the validated registries for subsequent application change-detection plan steps.
registries="$(az resource list --resource-group "$AZURE_RESOURCE_GROUP" \
  --resource-type Microsoft.ContainerRegistry/registries --name "$AZURE_CONTAINER_REGISTRY" --output json)"
# Gate application change-detection plan on the prerequisite expressed in this condition.
if ! jq -e 'type == "array" and length <= 1' <<< "$registries" >/dev/null; then
  # Provide the operator with status or guidance for application change-detection plan.
  echo "Invalid registry listing." >&2
  # Stop application change-detection plan when the current validation or operation cannot safely continue.
  exit 1
fi
# Gate application change-detection plan on the prerequisite expressed in this condition.
if jq -e 'length == 0' <<< "$registries" >/dev/null; then
  # Provide the operator with status or guidance for application change-detection plan.
  echo "Prototype registry is absent; the deployment plan is unavailable."
  # Stop application change-detection plan when the current validation or operation cannot safely continue.
  exit 0
fi
# Capture the Azure Container Registry login server for image validation for subsequent application change-detection plan steps.
registry="$(az acr show --name "$AZURE_CONTAINER_REGISTRY" --resource-group "$AZURE_RESOURCE_GROUP" \
  --query loginServer --output tsv)"
# Gate application change-detection plan on the prerequisite expressed in this condition.
if [[ ! "$registry" =~ ^[A-Za-z0-9][A-Za-z0-9.-]+$ ]]; then
  # Provide the operator with status or guidance for application change-detection plan.
  echo "Invalid registry login server." >&2
  # Stop application change-detection plan when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the validated apps for subsequent application change-detection plan steps.
apps="$(az containerapp list --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
# Gate application change-detection plan on the prerequisite expressed in this condition.
if ! jq -e 'type == "array" and all(.[]; .name | type == "string" and length > 0)' <<< "$apps" >/dev/null; then
  # Provide the operator with status or guidance for application change-detection plan.
  echo "Invalid Container Apps listing." >&2
  # Stop application change-detection plan when the current validation or operation cannot safely continue.
  exit 1
fi

# Snapshot each app's identity, active revisions, deployed image and verified baseline.
# Capture the validated targets for subsequent application change-detection plan steps.
targets='[]'
# Apply the application change-detection plan step to every item in the declared set.
for service in "${app_services[@]}"; do
  # Capture the validated project for subsequent application change-detection plan steps.
  project="$(service_project "$service")"
  # Capture the validated repository for subsequent application change-detection plan steps.
  repository="$(service_image "$service")"
  # Capture the validated app name for subsequent application change-detection plan steps.
  app_name="$(service_app_name "$service")"
  # Capture the number of matching Azure resources returned for the requested name for subsequent application change-detection plan steps.
  count="$(jq -r --arg name "$app_name" '[.[] | select(.name == $name)] | length' <<< "$apps")"
  # Gate application change-detection plan on the prerequisite expressed in this condition.
  if [[ "$count" == 0 ]]; then
    # Capture the validated targets for subsequent application change-detection plan steps.
    targets="$(jq -cn --argjson targets "$targets" --arg service "$service" \
      '$targets + [{service:$service,status:"missing",reason:"App is absent; create or repair its infrastructure before applying the plan"}]')"
    # Perform the next required step in application change-detection plan.
    continue
  # Gate application change-detection plan on the prerequisite expressed in this condition.
  elif [[ "$count" != 1 ]]; then
    # Provide the operator with status or guidance for application change-detection plan.
    echo "Duplicate Container App entries for $service." >&2
    # Stop application change-detection plan when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Capture the live application or job definition being checked before deployment for subsequent application change-detection plan steps.
  app="$(az containerapp show --name "$app_name" --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
  # Capture the validated id for subsequent application change-detection plan steps.
  id="$(jq -er '.id | select(type == "string" and length > 0)' <<< "$app")"
  # Capture the repository mapping for the selected service image for subsequent application change-detection plan steps.
  image="$(jq -er '.properties.template.containers | select(length == 1) | .[0].image | select(type == "string" and length > 0)' <<< "$app")"
  # Gate application change-detection plan on the prerequisite expressed in this condition.
  if ! jq -e '.properties.configuration.activeRevisionsMode == "Single"' <<< "$app" >/dev/null; then
    # Provide the operator with status or guidance for application change-detection plan.
    echo "$service must use single-revision mode before it can be planned." >&2
    # Stop application change-detection plan when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Capture the validated revisions for subsequent application change-detection plan steps.
  revisions="$(az containerapp revision list --name "$app_name" --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
  # Capture the validated active for subsequent application change-detection plan steps.
  active="$(jq -ce '
    if type != "array" then error("Invalid revision list") else
      [ .[] | select(.properties.active == true) |
        {name: .name, image: .properties.template.containers[0].image} ] | sort_by(.name)
    end' <<< "$revisions")"
  # Gate application change detection on the prerequisite being checked here.
  if ! jq -e 'all(.[]; (.name | type == "string" and length > 0) and (.image | type == "string" and length > 0))' <<< "$active" >/dev/null; then
    # Provide the operator with status or guidance for application change detection.
    echo "$service returned an invalid active revision." >&2
    # Stop application change detection when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Record state needed by subsequent steps in application change detection.
  baseline="$(jq -r '.tags["pd-deployed-commit"] // ""' <<< "$app")"
  # Record state needed by subsequent steps in application change detection.
  digest="$(jq -r '.tags["pd-deployed-digest"] // ""' <<< "$app")"
  # Record state needed by subsequent steps in application change detection.
  status=deploy
  # Record state needed by subsequent steps in application change detection.
  reason="Unverified deployment baseline; rebuild and review"
  # Gate application change detection on the prerequisite being checked here.
  if [[ "$baseline" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^sha256:[0-9a-f]{64}$ &&
        # Perform the next required step in application change detection.
        "$image" == "$registry/$repository@$digest" ]] &&
     # Extract or validate structured state required by application change detection.
     jq -e --arg image "$image" 'length == 1 and .[0].image == $image' <<< "$active" >/dev/null; then
    # Gate application change detection on the prerequisite being checked here.
    if ! git merge-base --is-ancestor "$baseline" "$GITHUB_SHA"; then
      # Provide the operator with status or guidance for application change detection.
      echo "$service has a deployed commit that is not an ancestor of the target; inspect it before planning." >&2
      # Stop application change detection when the current validation or operation cannot safely continue.
      exit 1
    fi
    # Record state needed by subsequent steps in application change detection.
    changed="$(python3 infra/deployment/affected.py \
      --project "$project/$project.csproj" --base "$baseline" --head "$GITHUB_SHA")"
    case "$changed" in
      # Perform the next required step in application change detection.
      true)
        # Complete this separate operation before continuing the workflow.
        reason="Project inputs changed since the verified deployment" ;;
      # Perform the next required step in application change detection.
      false)
        # Complete this separate operation before continuing the workflow.
        status=unchanged;
          # Complete this separate operation before continuing the workflow.
          reason="No project input changes since the verified deployment" ;;
      # Perform the next required step in application change detection.
      *)
        # Give the operator the status needed to understand this branch.
        echo "Invalid change detection result for $service." >&2;
          # Stop or report failure to the caller before later deployment steps run.
          exit 1 ;;
    esac
  fi
  # Record state needed by subsequent steps in application change detection.
  targets="$(jq -cn --argjson targets "$targets" --arg service "$service" --arg id "$id" \
    --arg image "$image" --argjson active "$active" --arg baseline "$baseline" --arg digest "$digest" \
    --arg status "$status" --arg reason "$reason" \
    '$targets + [{service:$service,id:$id,sourceImage:$image,activeRevisions:$active,sourceCommit:$baseline,sourceDigest:$digest,status:$status,reason:$reason}]')"
done

# Track bootstrap state separately because schema migrations must precede app releases.
jobs="$(az containerapp job list --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
# Record state needed by subsequent steps in application change detection.
job_count="$(jq -er 'if type == "array" then
  [.[] | select(.name == "job-pd-mortgage-db-bootstrap")] | length
  else error("Invalid job listing") end' <<< "$jobs")"
# Gate application change detection on the prerequisite being checked here.
if [[ "$job_count" -gt 1 ]]; then
  # Provide the operator with status or guidance for application change detection.
  echo "Duplicate bootstrap jobs were returned." >&2
  # Stop application change detection when the current validation or operation cannot safely continue.
  exit 1
fi
# Record state needed by subsequent steps in application change detection.
bootstrap_id=''
# Record state needed by subsequent steps in application change detection.
bootstrap_image=''
# Record state needed by subsequent steps in application change detection.
bootstrap_fingerprint=''
# Record state needed by subsequent steps in application change detection.
bootstrap_commit=''
# Record state needed by subsequent steps in application change detection.
bootstrap_digest=''
# Gate application change detection on the prerequisite being checked here.
if [[ "$job_count" == 1 ]]; then
  # Record state needed by subsequent steps in application change detection.
  job="$(az containerapp job show --name "$(service_job_name database-bootstrap)" --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
  # Record state needed by subsequent steps in application change detection.
  bootstrap_id="$(jq -er '.id | select(type == "string" and length > 0)' <<< "$job")"
  # Record state needed by subsequent steps in application change detection.
  bootstrap_image="$(jq -er '.properties.template.containers | select(length == 1) | .[0].image | select(type == "string" and length > 0)' <<< "$job")"
  # Record state needed by subsequent steps in application change detection.
  bootstrap_fingerprint="$(bootstrap_fingerprint <<< "$job")"
  # Record state needed by subsequent steps in application change detection.
  bootstrap_commit="$(jq -r '.tags["pd-bootstrap-commit"] // ""' <<< "$job")"
  # Record state needed by subsequent steps in application change detection.
  bootstrap_digest="$(jq -r '.tags["pd-bootstrap-digest"] // ""' <<< "$job")"
fi
# Record state needed by subsequent steps in application change detection.
bootstrap_build=true
# Record state needed by subsequent steps in application change detection.
bootstrap_reason="Bootstrap is missing or its baseline is unverified; build and run it after reviewing migration compatibility"
# Gate application change detection on the prerequisite being checked here.
if [[ "$bootstrap_commit" =~ ^[0-9a-f]{40}$ ]] &&
   # Perform the next required step in application change detection.
   ! git merge-base --is-ancestor "$bootstrap_commit" "$GITHUB_SHA"; then
  # Provide the operator with status or guidance for application change detection.
  echo "The bootstrap commit is not an ancestor of the target; inspect it before planning." >&2
  # Stop application change detection when the current validation or operation cannot safely continue.
  exit 1
fi
# Gate application change detection on the prerequisite being checked here.
if [[ "$bootstrap_commit" =~ ^[0-9a-f]{40}$ && "$bootstrap_digest" =~ ^sha256:[0-9a-f]{64}$ &&
      # Perform the next required step in application change detection.
      "$bootstrap_image" == "$registry/database-bootstrap@$bootstrap_digest" ]]; then
  # Record state needed by subsequent steps in application change detection.
  bootstrap_project="$(service_project database-bootstrap)"
  # Record state needed by subsequent steps in application change detection.
  bootstrap_build="$(python3 infra/deployment/affected.py \
    --project "$bootstrap_project/$bootstrap_project.csproj" --base "$bootstrap_commit" --head "$GITHUB_SHA")"
  case "$bootstrap_build" in
    # Perform the next required step in application change detection.
    true)
      # Complete this separate operation before continuing the workflow.
      bootstrap_reason="Bootstrap inputs changed; build and run after reviewing migration compatibility" ;;
    # Perform the next required step in application change detection.
    false)
      # Complete this separate operation before continuing the workflow.
      bootstrap_reason="No bootstrap input changes detected" ;;
    # Perform the next required step in application change detection.
    *)
      # Give the operator the status needed to understand this branch.
      echo "Invalid bootstrap change detection result." >&2;
        # Stop or report failure to the caller before later deployment steps run.
        exit 1 ;;
  esac
fi

# Emit the complete plan as one artifact for later review and drift checks.
jq -n --arg commit "$GITHUB_SHA" --arg subscription "$AZURE_SUBSCRIPTION_ID" \
  --arg group "$AZURE_RESOURCE_GROUP" --arg registry "$AZURE_CONTAINER_REGISTRY" \
  --argjson targets "$targets" --argjson bootstrapBuild "$bootstrap_build" \
  --arg bootstrapReason "$bootstrap_reason" --arg bootstrapId "$bootstrap_id" \
  --arg bootstrapImage "$bootstrap_image" --arg bootstrapCommit "$bootstrap_commit" \
  --arg bootstrapDigest "$bootstrap_digest" --arg bootstrapFingerprint "$bootstrap_fingerprint" \
  '{commit:$commit,subscription:$subscription,resourceGroup:$group,registry:$registry,targets:$targets,bootstrapBuild:$bootstrapBuild,bootstrapReason:$bootstrapReason,bootstrap:{id:$bootstrapId,sourceImage:$bootstrapImage,sourceCommit:$bootstrapCommit,sourceDigest:$bootstrapDigest,fingerprint:$bootstrapFingerprint}}' > "$APP_PLAN"
