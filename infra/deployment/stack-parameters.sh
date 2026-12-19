#!/usr/bin/env bash
# Make the workflow stop on command failures, unset variables, and broken pipelines.
set -euo pipefail
# Resolve deployment settings and write a Bicep parameter file for one target.
# Secret inputs are passed through the environment and written only to a mode-600 file.
# Perform the next required step in deployment parameter generation.
cd "$(dirname "$0")/../.."
# Load shared helpers used by deployment parameter generation.
source infra/deployment/services.sh
source infra/deployment/resend-settings.sh
source infra/deployment/deployment-mode.sh
source infra/deployment/custom-domain-bindings.sh

# Fail fast when required configuration is unavailable for deployment parameter generation.
: "${AZURE_SUBSCRIPTION_ID:?Missing AZURE_SUBSCRIPTION_ID}"
# Fail fast when required configuration is unavailable for deployment parameter generation.
: "${AZURE_RESOURCE_GROUP:?Missing AZURE_RESOURCE_GROUP}"
# Fail fast when required configuration is unavailable for deployment parameter generation.
: "${AZURE_CONTAINER_REGISTRY:?Missing AZURE_CONTAINER_REGISTRY}"
# Fail fast when required configuration is unavailable for deployment parameter generation.
: "${AZURE_SQL_SERVER:?Missing AZURE_SQL_SERVER}"
# Fail fast when required configuration is unavailable for deployment parameter generation.
: "${AZURE_STORAGE_ACCOUNT:?Missing AZURE_STORAGE_ACCOUNT}"
# Fail fast when required configuration is unavailable for deployment parameter generation.
: "${AZURE_CLIENT_ID:?Missing AZURE_CLIENT_ID}"
# Fail fast when required configuration is unavailable for deployment parameter generation.
: "${STACK_TARGET:?Missing STACK_TARGET}"
# Fail fast when required configuration is unavailable for deployment parameter generation.
: "${STACK_PARAMETERS:?Missing STACK_PARAMETERS}"
# Gate deployment parameter generation on the prerequisite expressed in this condition.
if [[ "$STACK_TARGET" != foundation ]]; then
  # Fail fast when required configuration is unavailable for deployment parameter generation.
  : "${STACK_IMAGE:?Missing STACK_IMAGE}"
  # Fail fast when required configuration is unavailable for deployment parameter generation.
  : "${MORTGAGE_API_CLIENT_ID:?Missing MORTGAGE_API_CLIENT_ID}"
  # Fail fast when required configuration is unavailable for deployment parameter generation.
  : "${STAFF_CLIENT_ID:?Missing STAFF_CLIENT_ID}"
  # Fail fast when required configuration is unavailable for deployment parameter generation.
  : "${STAFF_CLIENT_SECRET:?Missing STAFF_CLIENT_SECRET}"
  # Fail fast when required configuration is unavailable for deployment parameter generation.
  : "${PRODUCTS_API_KEY:?Missing PRODUCTS_API_KEY}"
  # Fail fast when required configuration is unavailable for deployment parameter generation.
  : "${ELIGIBILITY_API_KEY:?Missing ELIGIBILITY_API_KEY}"
fi
if [[ ( "$STACK_TARGET" == mortgages-web || "$STACK_TARGET" == staff-web ) && -n "${OPERATOR_HEALTH_KEY:-}" &&
      ! "$OPERATOR_HEALTH_KEY" =~ ^[0-9a-fA-F]{64}$ ]]; then
  echo "OPERATOR_HEALTH_KEY must be 32 random bytes encoded as hexadecimal." >&2
  exit 1
fi
if [[ "$STACK_TARGET" == mortgages-web ]]; then
  identity_count=0
  for value in "${CUSTOMER_IDENTITY_TENANT_ID:-}" "${CUSTOMER_IDENTITY_CLIENT_ID:-}" \
    "${CUSTOMER_IDENTITY_INSTANCE:-}" "${CUSTOMER_IDENTITY_CLIENT_SECRET:-}"; do
    [[ -z "$value" ]] || ((identity_count+=1))
  done
  if [[ "$identity_count" != 0 && "$identity_count" != 4 ]]; then
    echo "Configure all four CUSTOMER_IDENTITY settings, or leave all four unset." >&2
    exit 1
  fi
fi
if [[ "$STACK_TARGET" == mortgage-api && -n "${PROTOTYPE_DEMO_CUSTOMER_OBJECT_ID:-}" ]]; then
  guid='^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
  if [[ ! "${CUSTOMER_IDENTITY_TENANT_ID:-}" =~ $guid || ! "$PROTOTYPE_DEMO_CUSTOMER_OBJECT_ID" =~ $guid ||
        "${CUSTOMER_IDENTITY_TENANT_ID:-}" == 00000000-0000-0000-0000-000000000000 ||
        "$PROTOTYPE_DEMO_CUSTOMER_OBJECT_ID" == 00000000-0000-0000-0000-000000000000 ]]; then
    echo "Demo customer seeding requires valid non-empty customer tenant and object IDs." >&2
    exit 1
  fi
fi

# Fail before querying Azure if the telemetry protocol is unsupported.
case "${OTLP_PROTOCOL:-grpc}" in
  # Perform the next required step in deployment parameter generation.
  grpc|http/protobuf) ;;
  # Handle this input or result as a distinct branch of the workflow.
  *)
    # Give the operator the status needed to understand this branch.
    echo "OTLP_PROTOCOL must be grpc or http/protobuf." >&2;
      # Stop or report failure to the caller before later deployment steps run.
      exit 1 ;;
esac

# Confirm Azure CLI is using the subscription configured for this deployment.
if [[ "$(az account show --query id --output tsv)" != "$AZURE_SUBSCRIPTION_ID" ]]; then
  # Provide the operator with status or guidance for deployment parameter generation.
  echo "Selected Azure subscription does not match the configured subscription." >&2
  # Stop deployment parameter generation when the current validation or operation cannot safely continue.
  exit 1
fi
# Capture the Azure resource-group ID returned by the account lookup for subsequent deployment parameter generation steps.
group="$(az group show --name "$AZURE_RESOURCE_GROUP" --output json)"
# Capture the validated group id for subsequent deployment parameter generation steps.
group_id="$(jq -er '.id | select(type == "string" and length > 0)' <<< "$group")"
# Capture the Azure region selected for the deployment for subsequent deployment parameter generation steps.
location="$(jq -er '.location | select(type == "string" and length > 0)' <<< "$group")"
# Capture the canonical resource-group ID expected for the configured subscription for subsequent deployment parameter generation steps.
expected_group="/subscriptions/$AZURE_SUBSCRIPTION_ID/resourceGroups/$AZURE_RESOURCE_GROUP"
# Gate deployment parameter generation on the prerequisite expressed in this condition.
if ! jq -en --arg group "$group_id" --arg expected "$expected_group" \
  '($group | ascii_downcase) == ($expected | ascii_downcase)' >/dev/null; then
  # Provide the operator with status or guidance for deployment parameter generation.
  echo "Resource group does not match the configured subscription." >&2
  # Stop deployment parameter generation when the current validation or operation cannot safely continue.
  exit 1
fi

# Perform the next required step in deployment parameter generation.
umask 077
# Capture the isolated working directory for temporary deployment artifacts for subsequent deployment parameter generation steps.
work="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-stack-parameters.XXXXXXXX")"
# Capture the validated output tmp for subsequent deployment parameter generation steps.
output_tmp=''
# Remove temporary template data and incomplete parameter output on exit.
# Define a reusable operation for deployment parameter generation.
cleanup() {
  # Capture the exit status of the operation being handled for subsequent deployment parameter generation steps.
  local status=$?
  # Gate deployment parameter generation on the prerequisite expressed in this condition.
  if [[ -n "$output_tmp" ]]; then
    # Complete this separate operation before continuing the workflow.
    rm -f -- "$output_tmp" || status=1; fi
  # Manage local files required by deployment parameter generation.
  rm -f -- "$work/template.json" "$work/config.json" || status=1
  # Manage local files required by deployment parameter generation.
  rmdir "$work" || status=1
  # Stop deployment parameter generation when the current validation or operation cannot safely continue.
  exit "$status"
}
# Coordinate a required shell operation in deployment parameter generation.
trap cleanup EXIT

# Foundation needs the deployment principal and decides whether SQL must be created.
# Gate deployment parameter generation on the prerequisite expressed in this condition.
if [[ "$STACK_TARGET" == foundation ]]; then
  # Capture the validated principal for subsequent deployment parameter generation steps.
  principal="$(az ad sp show --id "$AZURE_CLIENT_ID" --query id --output tsv)"
  # Gate deployment parameter generation on the prerequisite expressed in this condition.
  if [[ ! "$principal" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
    # Provide the operator with status or guidance for deployment parameter generation.
    echo "The deployment principal object ID could not be resolved." >&2
    # Stop deployment parameter generation when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Capture the validated servers for subsequent deployment parameter generation steps.
  servers="$(az sql server list --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
  # Capture the validated sql count for subsequent deployment parameter generation steps.
  sql_count="$(jq -er --arg name "$AZURE_SQL_SERVER" '
    if type == "array" then
      [.[] | select(.name == $name)] | length
    else error("Invalid SQL server listing") end' <<< "$servers")"
  # Gate deployment parameter generation on the prerequisite being checked here.
  if [[ "$sql_count" -gt 1 ]]; then
    # Provide the operator with status or guidance for deployment parameter generation.
    echo "Duplicate SQL servers were returned." >&2
    # Stop deployment parameter generation when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Record state needed by subsequent steps in deployment parameter generation.
  create_sql=false
  # Gate deployment parameter generation on the prerequisite being checked here.
  if [[ "$sql_count" == 0 ]]; then
    # Complete this separate operation before continuing the workflow.
    create_sql=true; fi
  # Foundation parameters contain shared resource names, alert settings and SQL ownership.
  jq -n --arg location "$location" --arg principal "$principal" \
    --arg registry "$AZURE_CONTAINER_REGISTRY" --arg sql "$AZURE_SQL_SERVER" \
    --arg storage "$AZURE_STORAGE_ACCOUNT" --argjson create_sql "$create_sql" '{
      location:$location, containerRegistryName:$registry,
      containerAppEnvironmentName:"cae-pd-mortgage-prototype", sqlServerName:$sql,
      documentStorageAccountName:$storage, pipelinePrincipalId:$principal,
      pipelinePrincipalType:"ServicePrincipal", createSqlServer:$create_sql,
      deployAlerts:true, alertEmail:(env.AZURE_ALERT_EMAIL // "")
    } + (if (env.AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT // "") != "" then
      {documentAnalysisName:env.AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT} else {} end)
      + (if (env.AZURE_TRAINING_STORAGE_ACCOUNT // "") != "" then
      {documentTrainingStorageName:env.AZURE_TRAINING_STORAGE_ACCOUNT} else {} end)
      + (if (env.AZURE_SERVICE_BUS_NAMESPACE // "") != "" then
      {serviceBusNamespaceName:env.AZURE_SERVICE_BUS_NAMESPACE} else {} end)' > "$work/config.json"
  # Record state needed by subsequent steps in deployment parameter generation.
  template=infra/foundation.bicep
# Handle the alternate path when the preceding condition does not match.
else
  # Application parameters are resolved from deployed dependencies and retained identities.
  service_image "$STACK_TARGET" >/dev/null
  # Record state needed by subsequent steps in deployment parameter generation.
  template="infra/apps/$STACK_TARGET.bicep"
  # Gate deployment parameter generation on the prerequisite being checked here.
  if [[ ! -f "$template" ]]; then
    # Provide the operator with status or guidance for deployment parameter generation.
    echo "The application template is missing for $STACK_TARGET." >&2
    # Stop deployment parameter generation when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Record state needed by subsequent steps in deployment parameter generation.
  registry="$(az acr show --name "$AZURE_CONTAINER_REGISTRY" --resource-group "$AZURE_RESOURCE_GROUP" \
    --query loginServer --output tsv)"
  # Gate deployment parameter generation on the prerequisite being checked here.
  if [[ ! "$registry" =~ ^[A-Za-z0-9][A-Za-z0-9.-]*\.[A-Za-z0-9.-]+$ ]]; then
    # Provide the operator with status or guidance for deployment parameter generation.
    echo "The registry returned an invalid login server." >&2
    # Stop deployment parameter generation when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Record state needed by subsequent steps in deployment parameter generation.
  identities="$(az identity list --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
  # Gate deployment parameter generation on the prerequisite being checked here.
  if ! jq -e --arg group "$group_id" '
    type == "array" and all(.[];
      (.name | type == "string" and length > 0) and
      (.clientId | type == "string" and length > 0) and
      (.name as $name | .id | type == "string" and
        ascii_downcase == (($group + "/providers/Microsoft.ManagedIdentity/userAssignedIdentities/" + $name) | ascii_downcase)))
  ' <<< "$identities" >/dev/null; then
    # Provide the operator with status or guidance for deployment parameter generation.
    echo "The managed identity listing is invalid or out of scope." >&2
    # Stop deployment parameter generation when the current validation or operation cannot safely continue.
    exit 1
  fi
  # Query only dependencies required by this service, so deployment order stays explicit.
  sql_fqdn=''
  # Gate deployment parameter generation on the prerequisite being checked here.
  if [[ "$STACK_TARGET" == products-api || "$STACK_TARGET" == mortgage-api ||
        # Perform the next required step in deployment parameter generation.
        "$STACK_TARGET" == notifications-worker || "$STACK_TARGET" == mortgages-web ||
        # Perform the next required step in deployment parameter generation.
        "$STACK_TARGET" == database-bootstrap || "$STACK_TARGET" == outbox-publisher ]]; then
    # Record state needed by subsequent steps in deployment parameter generation.
    sql="$(az sql server show --name "$AZURE_SQL_SERVER" --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
    # Record state needed by subsequent steps in deployment parameter generation.
    sql_fqdn="$(jq -er '.fullyQualifiedDomainName | select(type == "string" and length > 0)' <<< "$sql")"
  fi
  # Record state needed by subsequent steps in deployment parameter generation.
  servicebus_name=''
  # Record state needed by subsequent steps in deployment parameter generation.
  servicebus_fqdn=''
  # Gate deployment parameter generation on the prerequisite being checked here.
  if [[ "$STACK_TARGET" == mortgage-api || "$STACK_TARGET" == notifications-worker ||
        # Perform the next required step in deployment parameter generation.
        "$STACK_TARGET" == outbox-publisher ]]; then
    # Record state needed by subsequent steps in deployment parameter generation.
    namespaces="$(az servicebus namespace list --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
    # Record state needed by subsequent steps in deployment parameter generation.
    namespace="$(jq -cer --arg configured "${AZURE_SERVICE_BUS_NAMESPACE:-}" '
      [ .[] | select(.name | type == "string" and
        (if $configured != "" then . == $configured else test("^mortgage-sb-[a-z0-9]{13}$") end)) ] |
      if length == 1 then
        .[0] else error("Expected one prototype Service Bus namespace") end
    ' <<< "$namespaces")"
    # Record state needed by subsequent steps in deployment parameter generation.
    servicebus_name="$(jq -er '.name' <<< "$namespace")"
    # Record state needed by subsequent steps in deployment parameter generation.
    servicebus_fqdn="$(jq -er '.serviceBusEndpoint | select(type == "string" and startswith("https://")) | ltrimstr("https://") | rtrimstr("/") | split(":")[0]' <<< "$namespace")"
  fi

  # Record state needed by subsequent steps in deployment parameter generation.
  products_fqdn=''
  # Record state needed by subsequent steps in deployment parameter generation.
  eligibility_fqdn=''
  # Record state needed by subsequent steps in deployment parameter generation.
  mortgage_fqdn=''
  customer_fqdn=''
  # Gate deployment parameter generation on the prerequisite being checked here.
  if [[ "$STACK_TARGET" == mortgage-api ]]; then
    # Record state needed by subsequent steps in deployment parameter generation.
    products_fqdn="$(az containerapp show --resource-group "$AZURE_RESOURCE_GROUP" --name "$(service_app_name products-api)" \
      --query properties.configuration.ingress.fqdn --output tsv)"
    # Record state needed by subsequent steps in deployment parameter generation.
    eligibility_fqdn="$(az containerapp show --resource-group "$AZURE_RESOURCE_GROUP" --name "$(service_app_name eligibility-api)" \
      --query properties.configuration.ingress.fqdn --output tsv)"
  # Gate deployment parameter generation on the prerequisite being checked here.
  elif [[ "$STACK_TARGET" == staff-web || "$STACK_TARGET" == mortgages-web ]]; then
    # Record state needed by subsequent steps in deployment parameter generation.
    mortgage_fqdn="$(az containerapp show --resource-group "$AZURE_RESOURCE_GROUP" --name "$(service_app_name mortgage-api)" \
      --query properties.configuration.ingress.fqdn --output tsv)"
  fi
  if [[ "$STACK_TARGET" == staff-web && -n "${OPERATOR_HEALTH_KEY:-}" ]]; then
    customer_name="$(service_app_name mortgages-web)"
    customer_environment="$(service_environment_name mortgages-web)"
    customer_app="$(az containerapp show --resource-group "$AZURE_RESOURCE_GROUP" --name "$customer_name" \
      --query '{id:id,environmentId:properties.environmentId,external:properties.configuration.ingress.external,fqdn:properties.configuration.ingress.fqdn}' --output json)"
    customer_env="$(az containerapp env show --resource-group "$AZURE_RESOURCE_GROUP" --name "$customer_environment" \
      --query '{id:id,defaultDomain:properties.defaultDomain}' --output json)"
    customer_fqdn="$(jq -ner --argjson app "$customer_app" --argjson env "$customer_env" \
      --arg group "$group_id" --arg name "$customer_name" --arg environment "$customer_environment" '
      ($group + "/providers/Microsoft.App/managedEnvironments/" + $environment | ascii_downcase) as $environmentId |
      ($env.defaultDomain // "" | ascii_downcase) as $domain |
      ($app.fqdn // "" | ascii_downcase) as $host |
      if ($app.id // "" | ascii_downcase) == ($group + "/providers/Microsoft.App/containerApps/" + $name | ascii_downcase) and
         ($env.id // "" | ascii_downcase) == $environmentId and
         ($app.environmentId // "" | ascii_downcase) == $environmentId and $app.external == true and
         ($domain | test("^[a-z0-9][a-z0-9-]*(\\.[a-z0-9][a-z0-9-]*)*\\.azurecontainerapps\\.io$")) and
         $host == ($name + "." + $domain)
      then $host else error("Customer app hostname or environment could not be verified") end')"
  fi
  # Apply the deployment parameter generation step to each item in this declared set.
  for hostname in "$sql_fqdn" "$servicebus_fqdn" "$products_fqdn" "$eligibility_fqdn" "$mortgage_fqdn"; do
    # Gate deployment parameter generation on the prerequisite being checked here.
    if [[ -n "$hostname" && ! "$hostname" =~ ^[A-Za-z0-9][A-Za-z0-9.-]*\.[A-Za-z0-9.-]+$ ]]; then
      # Provide the operator with status or guidance for deployment parameter generation.
      echo "A dependency returned an invalid hostname." >&2
      # Stop deployment parameter generation when the current validation or operation cannot safely continue.
      exit 1
    fi
  done
  # Reuse existing Bicep ownership tags when updating; new resources receive the standard tags.
  if [[ "$STACK_TARGET" == database-bootstrap ]]; then
    # Record state needed by subsequent steps in deployment parameter generation.
    app_name="$(service_job_name "$STACK_TARGET")"
    # Record state needed by subsequent steps in deployment parameter generation.
    available="$(az containerapp job list --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
  # Handle the alternate path when the preceding condition does not match.
  else
    # Record state needed by subsequent steps in deployment parameter generation.
    app_name="$(service_app_name "$STACK_TARGET")"
    # Record state needed by subsequent steps in deployment parameter generation.
    available="$(az containerapp list --resource-group "$AZURE_RESOURCE_GROUP" --output json)"
  fi
  # Record state needed by subsequent steps in deployment parameter generation.
  environment_name="$(service_environment_name "$STACK_TARGET")"
  # Record state needed by subsequent steps in deployment parameter generation.
  count="$(jq -er --arg name "$app_name" \
    'if type == "array" then
      [.[] | select(.name == $name)] | length else error("Invalid resource list") end' <<< "$available")"
  if [[ "$count" == 0 ]]; then
    # Record state needed by subsequent steps in deployment parameter generation.
    tags='{"application":"pd-mortgages-demo","managedBy":"bicep"}'
  # Gate deployment parameter generation on the prerequisite being checked here.
  elif [[ "$count" == 1 ]]; then
    # Gate deployment parameter generation on the prerequisite being checked here.
    if [[ "$STACK_TARGET" == database-bootstrap ]]; then
      # Record state needed by subsequent steps in deployment parameter generation.
      app="$(az containerapp job show --resource-group "$AZURE_RESOURCE_GROUP" --name "$app_name" --output json)"
    # Handle the alternate path when the preceding condition does not match.
    else
      # Record state needed by subsequent steps in deployment parameter generation.
      app="$(az containerapp show --resource-group "$AZURE_RESOURCE_GROUP" --name "$app_name" --output json)"
    fi
    # Record state needed by subsequent steps in deployment parameter generation.
    tags="$(jq -ce '.tags | select(type == "object" and .application == "pd-mortgages-demo" and .managedBy == "bicep")' <<< "$app")"
  # Handle the alternate path when the preceding condition does not match.
  else
    # Provide the operator with status or guidance for deployment parameter generation.
    echo "Duplicate resources named $app_name were returned." >&2
    # Stop deployment parameter generation when the current validation or operation cannot safely continue.
    exit 1
  fi
  custom_domains='[]'
  if [[ "$count" == 1 && ( "$STACK_TARGET" == staff-web || "$STACK_TARGET" == mortgages-web ) ]]; then
    custom_domains="$(custom_domain_bindings <<< "$app")"
  fi
  # Translate discovered Azure values and configured secrets into template parameter names.
  jq -n --argjson identities "$identities" --argjson tags "$tags" --arg group "$group_id" \
    --arg registry "$registry" --arg sql "$sql_fqdn" --arg sb_name "$servicebus_name" \
    --arg sb_fqdn "$servicebus_fqdn" --arg target "$STACK_TARGET" --arg image "$STACK_IMAGE" \
    --arg location "$location" --arg products_fqdn "$products_fqdn" \
    --arg eligibility_fqdn "$eligibility_fqdn" --arg mortgage_fqdn "$mortgage_fqdn" --arg customer_fqdn "$customer_fqdn" \
    --arg environment "$environment_name" --arg app_name "$app_name" --argjson domains "$custom_domains" '
    def identity($suffix):
      [ $identities[] | select(.name == ("mortgage-demo-env-" + $suffix)) ] |
      if length == 1 then
        .[0] elif length == 0 then null else error("Managed identity is ambiguous: " + $suffix) end;
    {
      registryServer:$registry, pullIdentityId:identity("pull").id,
      environmentId:($group + "/providers/Microsoft.App/managedEnvironments/" + $environment),
      mortgagesIdentityClientId:identity("mortgages").clientId,
      productsIdentityClientId:identity("products").clientId,
      customerSessionsIdentityClientId:identity("customer-sessions").clientId,
      notificationsIdentityClientId:identity("notifications").clientId,
      outboxPublisherIdentityClientId:identity("outbox-publisher").clientId,
      bootstrapIdentityClientId:identity("bootstrap").clientId,
      staffIdentityClientId:identity("staff").clientId,
      sqlServerFqdn:$sql, serviceBusFqdn:$sb_fqdn, serviceBusName:$sb_name,
      serviceBusQueueName:"queue-submission-notifications",
      productsApiFqdn:$products_fqdn, eligibilityApiFqdn:$eligibility_fqdn,
      mortgageApiFqdn:$mortgage_fqdn, customerWebFqdn:$customer_fqdn,
      mortgagesIdentityName:identity("mortgages").name,
      productsIdentityName:identity("products").name,
      customerSessionsIdentityName:identity("customer-sessions").name,
      notificationsIdentityName:identity("notifications").name,
      outboxPublisherIdentityName:identity("outbox-publisher").name,
      notificationsScalerIdentityId:identity("notifications-scaler").id,
      notificationsIdentityId:identity("notifications").id,
      outboxPublisherIdentityId:identity("outbox-publisher").id,
      customerSessionsIdentityId:identity("customer-sessions").id,
      mortgagesIdentityId:identity("mortgages").id,
      productsIdentityId:identity("products").id,
      bootstrapIdentityId:identity("bootstrap").id,
      staffIdentityId:identity("staff").id,
      storageName:env.AZURE_STORAGE_ACCOUNT, appName:$app_name, name:$app_name,
      documentAnalysisEndpoint:("https://" + (if (env.AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT // "") == ""
        then env.AZURE_STORAGE_ACCOUNT + "-ai" else env.AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT end) + ".cognitiveservices.azure.com/"),
      mortgageApiClientId:env.MORTGAGE_API_CLIENT_ID, staffClientId:env.STAFF_CLIENT_ID,
      staffClientSecret:env.STAFF_CLIENT_SECRET, productServiceApiKey:env.PRODUCTS_API_KEY,
      eligibilityServiceApiKey:env.ELIGIBILITY_API_KEY,
      operatorHealthKey:(env.OPERATOR_HEALTH_KEY // ""),
      customerIdentityTenantId:(env.CUSTOMER_IDENTITY_TENANT_ID // ""),
      demoCustomerObjectId:(env.PROTOTYPE_DEMO_CUSTOMER_OBJECT_ID // ""),
      customerIdentityClientId:(env.CUSTOMER_IDENTITY_CLIENT_ID // ""),
      customerIdentityInstance:(env.CUSTOMER_IDENTITY_INSTANCE // ""),
      customerIdentityClientSecret:(env.CUSTOMER_IDENTITY_CLIENT_SECRET // ""),
      notificationsMode:env.NOTIFICATIONS_MODE,
      resendKeyVaultSecretUri:env.RESEND_VAULT_SECRET_URI,
      resendFrom:env.RESEND_FROM, resendRecipient:env.RESEND_RECIPIENT,
      resendDailyLimit:(env.RESEND_DAILY_LIMIT | tonumber),
      environmentName:$environment, otlpEndpoint:(env.OTLP_ENDPOINT // ""),
      otlpProtocol:(env.OTLP_PROTOCOL | if . == null or . == "" then "grpc" else . end),
      deploymentMode:env.DEPLOYMENT_MODE,
      imageTag:"latest", imageRef:$image, customDomains:$domains,
      appTags:$tags, tags:$tags, location:$location
    }' > "$work/config.json"
fi
# Generate only parameters declared by the selected template and fail on any missing required input.
az bicep build --file "$template" --stdout > "$work/template.json"
# Record state needed by subsequent steps in deployment parameter generation.
output_tmp="$(mktemp "${STACK_PARAMETERS}.tmp.XXXXXXXX")"
# Extract or validate structured state required by deployment parameter generation.
jq -n --slurpfile template "$work/template.json" --slurpfile config "$work/config.json" '
  $template[0].parameters as $parameters | $config[0] as $config |
  ([ $parameters | to_entries[] | select(.value.defaultValue == null and
      ($config[.key] == null or ($config[.key] == "" and .key != "otlpEndpoint"))) | .key ]) as $missing |
  if ($missing | length) != 0 then error("Missing required stack inputs: " + ($missing | join(", ")))
  else {parameters: ($parameters | with_entries(
    select($config[.key] != null) | .value = {value: $config[.key]}
  ))} end
' > "$output_tmp"
# Perform the next required step in deployment parameter generation.
mv -f -- "$output_tmp" "$STACK_PARAMETERS"
# Record state needed by subsequent steps in deployment parameter generation.
output_tmp=''
