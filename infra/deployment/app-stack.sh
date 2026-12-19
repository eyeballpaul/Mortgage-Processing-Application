#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail
# Check, apply or delete one application resource stack.
# Mutations are limited to validated owned resources for the selected service.
# Perform the next required step in application deployment stack reconciliation.
cd "$(dirname "$0")/../.."
# Load shared helpers used by application deployment stack reconciliation.
source infra/deployment/services.sh
source infra/deployment/custom-domain-bindings.sh

# Fail fast when required configuration is unavailable for application deployment stack reconciliation.
: "${AZURE_SUBSCRIPTION_ID:?Missing AZURE_SUBSCRIPTION_ID}"
# Fail fast when required configuration is unavailable for application deployment stack reconciliation.
: "${AZURE_RESOURCE_GROUP:?Missing AZURE_RESOURCE_GROUP}"
# Fail fast when required configuration is unavailable for application deployment stack reconciliation.
: "${STACK_SERVICE:?Missing STACK_SERVICE}"
# Fail fast when required configuration is unavailable for application deployment stack reconciliation.
: "${STACK_ACTION:?Missing STACK_ACTION}"

# Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
if [[ ! "$STACK_SERVICE" =~ ^[a-z][a-z0-9-]{0,40}$ ]]; then
  # Provide the operator with status or guidance for application deployment stack reconciliation.
  echo "Invalid stack service name." >&2
  # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
  exit 1
fi
# Confirm the CLI context and resource-group ID before inspecting stack ownership.
# Confirm Azure CLI is using the subscription configured for this deployment.
if [[ "$(az account show --query id --output tsv)" != "$AZURE_SUBSCRIPTION_ID" ]]; then
  # Provide the operator with status or guidance for application deployment stack reconciliation.
  echo "Selected Azure subscription does not match the configured subscription." >&2
  # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the Azure resource-group ID returned by the account lookup for subsequent application deployment stack reconciliation steps.
group="$(az group show --name "$AZURE_RESOURCE_GROUP" --query id --output tsv)"
# Capture the canonical resource-group ID expected for the configured subscription for subsequent application deployment stack reconciliation steps.
expected_group="/subscriptions/$AZURE_SUBSCRIPTION_ID/resourceGroups/$AZURE_RESOURCE_GROUP"
# Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
if ! jq -en --arg group "$group" --arg expected "$expected_group" \
  '($group | ascii_downcase) == ($expected | ascii_downcase)' >/dev/null; then
  # Provide the operator with status or guidance for application deployment stack reconciliation.
  echo "Resource group does not match the configured subscription." >&2
  # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
  exit 1
fi
# Map each service to its primary resource. The publisher also owns its recovery
# job; the legacy publisher job is allowed only as a known migration source.
# Capture the deployment-stack name derived from the service key for subsequent application deployment stack reconciliation steps.
stack="pd-app-$STACK_SERVICE"
# Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
if [[ "$STACK_SERVICE" == database-bootstrap ]]; then
  # Capture the fully qualified Azure resource ID owned by this stack for subsequent application deployment stack reconciliation steps.
  resource_name="$(service_job_name "$STACK_SERVICE")"
  resource="$group/providers/Microsoft.App/jobs/$resource_name"
# Handle the fallback path when the preceding prerequisite did not pass.
else
  # Capture the fully qualified Azure resource ID owned by this stack for subsequent application deployment stack reconciliation steps.
  resource_name="$(service_app_name "$STACK_SERVICE")"
  resource="$group/providers/Microsoft.App/containerApps/$resource_name"
fi
# Capture the validated legacy publisher job for subsequent application deployment stack reconciliation steps.
legacy_publisher_job="$group/providers/Microsoft.App/jobs/mortgage-demo-env-outbox-publisher"
recovery_job="$group/providers/Microsoft.App/jobs/job-pd-mortgage-outbox-recovery"
# Capture the current deployment-stack inventory for subsequent application deployment stack reconciliation steps.
stacks="$(az stack group list --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
# Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
if ! jq -e --arg name "$stack" '
  type == "array" and ([.[] | select(.name == $name)] | length <= 1)
' <<< "$stacks" >/dev/null; then
  # Provide the operator with status or guidance for application deployment stack reconciliation.
  echo "Invalid or ambiguous deployment stack listing." >&2
  # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
  exit 1
fi
# Record whether the selected deployment stack is already present for subsequent application deployment stack reconciliation steps.
exists="$(jq -r --arg name "$stack" 'any(.[]; .name == $name)' <<< "$stacks")"
# Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
if [[ "$exists" == true ]]; then
  # Capture the current deployment-stack details for ownership validation for subsequent application deployment stack reconciliation steps.
  current="$(az stack group show --resource-group "$AZURE_RESOURCE_GROUP" --name "$stack" --output json)"
  # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
  if ! jq -e --arg name "$stack" --arg group "$group" --arg target "$STACK_SERVICE" \
    --arg resource "$resource" --arg legacy "$legacy_publisher_job" --arg recovery "$recovery_job" '
    (.id | type == "string" and ascii_downcase == (($group + "/providers/Microsoft.Resources/deploymentStacks/" + $name) | ascii_downcase)) and
    .tags["pd-owner"] == "mortgage-prototype" and .tags["pd-target"] == $target and
    (.resources | type == "array" and
      all(.[]; .status == "managed" and (.id | type == "string")) and
      ((map(.id | ascii_downcase) | sort) as $ids |
       ($ids == [($resource | ascii_downcase)] or
        ($target == "outbox-publisher" and
         ($ids == [($legacy | ascii_downcase)] or
          $ids == ([($resource | ascii_downcase), ($recovery | ascii_downcase)] | sort))))))
  ' <<< "$current" >/dev/null; then
    echo "Stack $stack has an unexpected owner or managed resource; no stack changes were made." >&2
    # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
    exit 1
  fi
# Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
elif [[ "$STACK_ACTION" == apply && "${ALLOW_CREATE:-false}" != true ]]; then
  # Provide the operator with status or guidance for application deployment stack reconciliation.
  echo "Application stack ownership is not initialized; creation must be explicitly planned." >&2
  # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
  exit 1
fi

# Read-only checks support orchestration; delete only permits services removed from inventory.
case "$STACK_ACTION" in
  # Handle this input or result as a distinct branch of the workflow.
  check)
    # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
    if [[ "$exists" != true ]]; then
      # Provide the operator with status or guidance for application deployment stack reconciliation.
      echo "Stack $stack is missing." >&2
      # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
      exit 1
    fi
    ;;
  # Handle this input or result as a distinct branch of the workflow.
  delete)
    # Apply the application deployment stack reconciliation step to every item in the declared set.
    for service in "${job_services[@]}"; do
      # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
      if [[ "$service" == "$STACK_SERVICE" ]]; then
        # Provide the operator with status or guidance for application deployment stack reconciliation.
        echo "$STACK_SERVICE is still declared and cannot be deleted." >&2
        # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
        exit 1
      fi
    done
    # Apply the application deployment stack reconciliation step to every item in the declared set.
    for service in "${app_services[@]}"; do
      # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
      if [[ "$service" == "$STACK_SERVICE" ]]; then
        # Provide the operator with status or guidance for application deployment stack reconciliation.
        echo "$STACK_SERVICE is still declared and cannot be deleted." >&2
        # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
        exit 1
      fi
    done
    # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
    if [[ "$exists" != true ]]; then
      # Provide the operator with status or guidance for application deployment stack reconciliation.
      echo "The removed application stack is absent; nothing to delete."
      # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
      exit 0
    fi
    # Provide the operator with status or guidance for application deployment stack reconciliation.
    echo "Deleting the owned stack and Container App $STACK_SERVICE."
    # Apply or configure the Azure state needed for application deployment stack reconciliation.
    az stack group delete --resource-group "$AZURE_RESOURCE_GROUP" --name "$stack" \
      --action-on-unmanage deleteResources --yes --output none
    ;;
  # Handle this input or result as a distinct branch of the workflow.
  apply)
    # Capture the validated expected environment id for subsequent application deployment stack reconciliation steps.
    expected_environment_id="$group/providers/Microsoft.App/managedEnvironments/$(service_environment_name "$STACK_SERVICE")"
    # Fail fast when required configuration is unavailable for application deployment stack reconciliation.
    : "${STACK_PARAMETERS:?Missing STACK_PARAMETERS}"
    # Fail fast when required configuration is unavailable for application deployment stack reconciliation.
    : "${STACK_IMAGE:?Missing STACK_IMAGE}"
    # Fail fast when required configuration is unavailable for application deployment stack reconciliation.
    : "${AZURE_CONTAINER_REGISTRY:?Missing AZURE_CONTAINER_REGISTRY}"
    # Capture the repository mapping for the selected service image for subsequent application deployment stack reconciliation steps.
    image="$(service_image "$STACK_SERVICE")"
    # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
    if [[ ! -f "$STACK_PARAMETERS" ]]; then
      # Provide the operator with status or guidance for application deployment stack reconciliation.
      echo "The stack parameter file is missing." >&2
      # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
      exit 1
    fi
    # Capture the Azure Container Registry login server for image validation for subsequent application deployment stack reconciliation steps.
    registry="$(az acr show --name "$AZURE_CONTAINER_REGISTRY" --resource-group "$AZURE_RESOURCE_GROUP" \
      --query loginServer --output tsv)"
    # Capture the validated image suffix for subsequent application deployment stack reconciliation steps.
    image_suffix="${STACK_IMAGE#"$registry/$image"}"
    # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
    if [[ ! "$registry" =~ ^[A-Za-z0-9][A-Za-z0-9.-]+$ ||
          # Perform the next required step in application deployment stack reconciliation.
          "$STACK_IMAGE" != "$registry/$image"* ||
          # Perform the next required step in application deployment stack reconciliation.
          ! "$image_suffix" =~ ^(:[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}|@sha256:[0-9a-f]{64})$ ]]; then
      # Provide the operator with status or guidance for application deployment stack reconciliation.
      echo "The stack image does not belong to the expected registry and repository." >&2
      # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
      exit 1
    fi
    # Capture the compiled application template to validate and fingerprint for subsequent application deployment stack reconciliation steps.
    template="infra/apps/$STACK_SERVICE.bicep"
    # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
    if [[ ! -f "$template" ]]; then
      # Provide the operator with status or guidance for application deployment stack reconciliation.
      echo "The application template is missing for $STACK_SERVICE." >&2
      # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
      exit 1
    fi
    # Capture the isolated working directory for temporary deployment artifacts for subsequent application deployment stack reconciliation steps.
    work="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-stack.XXXXXXXX")"
    # Remove temporary compiled templates and fingerprints on both success and failure.
    # Define a reusable operation for application deployment stack reconciliation.
    cleanup() {
      # Capture the exit status of the operation being handled for subsequent application deployment stack reconciliation steps.
      local status=$?
      # Manage local files required by application deployment stack reconciliation.
      rm -f -- "$work/template.json" "$work/config.json" || status=1
      # Manage local files required by application deployment stack reconciliation.
      rmdir "$work" || status=1
      # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
      exit "$status"
    }
    # Coordinate a required shell operation in application deployment stack reconciliation.
    trap cleanup EXIT
    # Restrict templates to exactly the service's owned resources before stack deployment.
    # Apply or configure the Azure state needed for application deployment stack reconciliation.
    az bicep build --file "$template" --stdout > "$work/template.json"
    # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
    if ! jq -e --arg service "$STACK_SERVICE" --arg resource "$resource_name" '
      (.resources | type == "array" and
        all(.[]; .condition == null and .copy == null and .scope == null)) and
      (if $service == "outbox-publisher" then
        ([.resources[] | {type, name}] | sort_by(.type, .name)) ==
        ([{type:"Microsoft.App/containerApps", name:$resource},
          {type:"Microsoft.App/jobs", name:"job-pd-mortgage-outbox-recovery"}] | sort_by(.type, .name))
      elif $service == "database-bootstrap" then
        (.resources | length == 1) and
        .resources[0].type == "Microsoft.App/jobs" and
        .resources[0].name == $resource
      elif $service == "notifications-worker" then
        (.resources | length == 1) and
        .resources[0].type == "Microsoft.App/containerApps" and .resources[0].name == $resource
      else
        (.resources | length == 1) and
        .resources[0].type == "Microsoft.App/containerApps" and
        (.resources[0].name == "[parameters('\''appName'\'')]" or .resources[0].name == "[parameters('\''name'\'')]")
      end)
    ' "$work/template.json" >/dev/null; then
      # Provide the operator with status or guidance for application deployment stack reconciliation.
      echo "The application stack template must declare exactly its owned resources." >&2
      # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
      exit 1
    fi
    # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
    if ! jq -e --arg service "$STACK_SERVICE" --arg resource "$resource_name" --arg image "$STACK_IMAGE" \
      --arg environment "$expected_environment_id" '
      .parameters.imageRef.value == $image and
      .parameters.environmentId.value == $environment and
      (if $service == "database-bootstrap" then
        .parameters.environmentName.value == "cae-pd-mortgage-prototype"
       elif $service == "outbox-publisher" then true
       elif $service == "notifications-worker" then true
       else (.parameters.appName.value // .parameters.name.value) == $resource end) and
      ((.parameters.appTags.value // .parameters.tags.value) |
        type == "object" and .application == "pd-mortgages-demo" and .managedBy == "bicep")
    ' "$STACK_PARAMETERS" >/dev/null; then
      echo "The stack parameters do not identify the expected application, image and tags." >&2
      # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
      exit 1
    fi
    # Compare the live resource to the intended ID, tags and immutable image before adoption.
    # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
    if [[ "$STACK_SERVICE" == database-bootstrap ]]; then
      # Capture the validated resource name for subsequent application deployment stack reconciliation steps.
      resource_name="$(service_job_name "$STACK_SERVICE")"
      # Capture the current app or job inventory used to validate deployment safety for subsequent application deployment stack reconciliation steps.
      available="$(az containerapp job list --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
    # Handle the fallback path when the preceding prerequisite did not pass.
    else
      # Capture the validated resource name for subsequent application deployment stack reconciliation steps.
      resource_name="$(service_app_name "$STACK_SERVICE")"
      # Capture the current app or job inventory used to validate deployment safety for subsequent application deployment stack reconciliation steps.
      available="$(az containerapp list --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
    fi
    # Capture the number of matching Azure resources returned for the requested name for subsequent application deployment stack reconciliation steps.
    count="$(jq -er --arg name "$resource_name" \
      'if type == "array" then
        [.[] | select(.name == $name)] | length else error("Invalid resource list") end' <<< "$available")"
    if [[ "$count" == 0 ]]; then
      # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
      if [[ "${ALLOW_CREATE:-false}" != true ]]; then
        # Provide the operator with status or guidance for application deployment stack reconciliation.
        echo "$resource_name is missing; creation must be explicitly planned." >&2
        # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
        exit 1
      fi
    # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
    elif [[ "$count" == 1 ]]; then
      # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
      if [[ "$STACK_SERVICE" == database-bootstrap ]]; then
        # Capture the live application or job definition being checked before deployment for subsequent application deployment stack reconciliation steps.
        app="$(az containerapp job show --resource-group "$AZURE_RESOURCE_GROUP" --name "$resource_name" --output json)"
      # Handle the fallback path when the preceding prerequisite did not pass.
      else
        # Capture the live application or job definition being checked before deployment for subsequent application deployment stack reconciliation steps.
        app="$(az containerapp show --resource-group "$AZURE_RESOURCE_GROUP" --name "$resource_name" --output json)"
      fi
      # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
      if ! jq -e --arg id "$resource" --arg image "$STACK_IMAGE" --slurpfile parameters "$STACK_PARAMETERS" '
        (.id | type == "string" and ascii_downcase == ($id | ascii_downcase)) and
        (.tags == ($parameters[0].parameters.appTags.value // $parameters[0].parameters.tags.value)) and
        (.properties.template.containers | length == 1 and .[0].image == $image)
      ' <<< "$app" >/dev/null; then
        # Provide the operator with status or guidance for application deployment stack reconciliation.
        echo "$resource_name does not match the planned owned resource, tags and image." >&2
        # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
        exit 1
      fi
      if [[ "$STACK_SERVICE" == staff-web || "$STACK_SERVICE" == mortgages-web ]]; then
        domains="$(custom_domain_bindings <<< "$app")"
        if ! jq -e --argjson domains "$domains" '.parameters.customDomains.value == $domains' "$STACK_PARAMETERS" >/dev/null; then
          echo "$resource_name custom domains changed since parameters were generated; retry deployment." >&2
          exit 1
        fi
      fi
    # Handle the fallback path when the preceding prerequisite did not pass.
    else
      # Provide the operator with status or guidance for application deployment stack reconciliation.
      echo "Duplicate resources named $resource_name were returned." >&2
      # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
      exit 1
    fi
    if [[ "$STACK_SERVICE" == outbox-publisher ]]; then
      jobs="$(az containerapp job list --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
      recovery_count="$(jq -er 'if type == "array" then [.[] | select(.name == "job-pd-mortgage-outbox-recovery")] | length else error("Invalid job listing") end' <<< "$jobs")"
      if [[ "$recovery_count" == 1 ]]; then
        recovery="$(az containerapp job show --resource-group "$AZURE_RESOURCE_GROUP" \
          --name job-pd-mortgage-outbox-recovery --output json)"
        if ! jq -e --arg id "$recovery_job" --arg image "$STACK_IMAGE" --slurpfile parameters "$STACK_PARAMETERS" '
          (.id | type == "string" and ascii_downcase == ($id | ascii_downcase)) and
          (.tags == $parameters[0].parameters.appTags.value) and
          (.properties.template.containers | length == 1 and .[0].image == $image)
        ' <<< "$recovery" >/dev/null; then
          echo "The recovery job does not match the planned owned resource, tags and image." >&2
          exit 1
        fi
      elif [[ "$recovery_count" != 0 ]]; then
        echo "Duplicate recovery jobs were returned." >&2
        exit 1
      fi
    fi
    # Exclude image and secret parameters from the stable configuration fingerprint.
    # Secret values are represented only by a keyed HMAC, never persisted in stack tags.
    # Extract or validate structured deployment state for application deployment stack reconciliation.
    jq -cS --slurpfile template "$work/template.json" '
      .parameters | to_entries | map(select(
        .key != "imageRef" and .key != "imageTag" and .key != "appTags" and .key != "tags" and
        (($template[0].parameters[.key].type // "" | ascii_downcase) != "securestring") and
        (($template[0].parameters[.key].type // "" | ascii_downcase) != "secureobject")
      )) | from_entries
    ' "$STACK_PARAMETERS" > "$work/config.json"
    # Capture the keyed fingerprint of secure parameters without exposing their values for subsequent application deployment stack reconciliation steps.
    secret_fingerprint=''
    # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
    if jq -e 'any(.parameters[]?; (.type | ascii_downcase) == "securestring" or
      (.type | ascii_downcase) == "secureobject")' "$work/template.json" >/dev/null; then
      # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
      if [[ -z "${DEPLOYMENT_FINGERPRINT_KEY:-}" ]]; then
        # Provide the operator with status or guidance for application deployment stack reconciliation.
        echo "Missing DEPLOYMENT_FINGERPRINT_KEY." >&2
        # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
        exit 1
      fi
      # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
      if [[ ! "$DEPLOYMENT_FINGERPRINT_KEY" =~ ^[0-9a-fA-F]{64}$ ]]; then
        # Provide the operator with status or guidance for application deployment stack reconciliation.
        echo "DEPLOYMENT_FINGERPRINT_KEY must be 32 random bytes encoded as hexadecimal." >&2
        # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
        exit 1
      fi
      # Capture the keyed fingerprint of secure parameters without exposing their values for subsequent application deployment stack reconciliation steps.
      secret_fingerprint="$(ruby -ropenssl -rjson - "$work/template.json" "$STACK_PARAMETERS" <<'RUBY'
template = JSON.parse(File.read(ARGV.fetch(0)))
parameters = JSON.parse(File.read(ARGV.fetch(1))).fetch('parameters')
names = template.fetch('parameters').keys.select do |name|
  %w[securestring secureobject].include?(template['parameters'][name].fetch('type').downcase)
end.sort
values = names.map { |name| [name, parameters.fetch(name).fetch('value')] }
key = [ENV.fetch('DEPLOYMENT_FINGERPRINT_KEY')].pack('H*')
print OpenSSL::HMAC.hexdigest('SHA256', key, JSON.generate(values))
RUBY
# Perform the next required step in application deployment stack reconciliation.
)"
    fi
    # Capture the stable configuration fingerprint used to detect an unchanged stack for subsequent application deployment stack reconciliation steps.
    fingerprint="$({ cat "$work/template.json" "$work/config.json"; printf '%s' "$secret_fingerprint"; } | openssl dgst -sha256 | awk '{print $NF}')"
    # A matching fingerprint is only a no-op while the owned resource still exists.
    # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
    if [[ "$exists" == true && "$count" == 1 &&
          ( "$STACK_SERVICE" != outbox-publisher ||
            ( "$recovery_count" == 1 && "$(jq '.resources | length' <<< "$current")" == 2 ) ) &&
          "$(jq -r '.tags["pd-template-sha"] // ""' <<< "$current")" == "$fingerprint" ]]; then
      # Provide the operator with status or guidance for application deployment stack reconciliation.
      echo "$STACK_SERVICE infrastructure template is unchanged."
      # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
      exit 0
    fi
    # Provide the operator with status or guidance for application deployment stack reconciliation.
    echo "Applying the owned infrastructure for $STACK_SERVICE."
    # Stack ownership tags and delete-on-unmanage behavior make future changes explicit.
    # Apply or configure the Azure state needed for application deployment stack reconciliation.
    az stack group create --resource-group "$AZURE_RESOURCE_GROUP" --name "$stack" \
      --template-file "$work/template.json" --parameters "@$STACK_PARAMETERS" \
      --deny-settings-mode none --action-on-unmanage deleteResources --resources-without-delete-support fail --yes \
      --tags "pd-owner=mortgage-prototype" "pd-target=$STACK_SERVICE" "pd-template-sha=$fingerprint" --output none
    # Capture the validated created for subsequent application deployment stack reconciliation steps.
    created="$(az stack group show --resource-group "$AZURE_RESOURCE_GROUP" --name "$stack" --output json)"
    # Gate application deployment stack reconciliation on the prerequisite expressed in this condition.
    if ! jq -e --arg resource "$resource" --arg recovery "$recovery_job" --arg target "$STACK_SERVICE" '
      .tags["pd-owner"] == "mortgage-prototype" and .tags["pd-target"] == $target and
      (.resources | type == "array" and
        all(.[]; .status == "managed" and (.id | type == "string")) and
        (map(.id | ascii_downcase) | sort) ==
          (if $target == "outbox-publisher" then
             [($resource | ascii_downcase), ($recovery | ascii_downcase)] | sort
           else [($resource | ascii_downcase)] end))
    ' <<< "$created" >/dev/null; then
      # Provide the operator with status or guidance for application deployment stack reconciliation.
      echo "Stack ownership could not be verified after deployment; inspect Azure before retrying." >&2
      # Stop application deployment stack reconciliation when the current validation or operation cannot safely continue.
      exit 1
    fi
    ;;
  # Handle this input or result as a distinct branch of the workflow.
  *)
    # Give the operator the status needed to understand this branch.
    echo "Invalid stack action." >&2;
      # Stop or report failure to the caller before later deployment steps run.
      exit 1 ;;
esac
