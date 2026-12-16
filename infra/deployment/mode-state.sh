#!/usr/bin/env bash

# These functions require AZURE_SUBSCRIPTION_ID and AZURE_RESOURCE_GROUP.
mode_group() {
  local account group expected
  : "${AZURE_SUBSCRIPTION_ID:?Missing AZURE_SUBSCRIPTION_ID}"
  : "${AZURE_RESOURCE_GROUP:?Missing AZURE_RESOURCE_GROUP}"
  account="$(az account show --query id --output tsv)" || return 1
  if [[ "$account" != "$AZURE_SUBSCRIPTION_ID" ]]; then
    echo "Selected Azure subscription does not match the configured subscription." >&2
    return 1
  fi
  group="$(az group show --name "$AZURE_RESOURCE_GROUP" --output json)" || return 1
  expected="/subscriptions/$AZURE_SUBSCRIPTION_ID/resourceGroups/$AZURE_RESOURCE_GROUP"
  if ! jq -e --arg expected "$expected" '
    (.id | type == "string" and ascii_downcase == ($expected | ascii_downcase)) and
    ((.tags == null) or (.tags | type == "object"))
  ' <<< "$group" >/dev/null; then
    echo "Resource group identity or tags are invalid." >&2
    return 1
  fi
  printf '%s\n' "$group"
}

mode_check_apps() {
  local mode="$1" apps
  apps="$(az containerapp list --resource-group "$AZURE_RESOURCE_GROUP" --output json)" || return 1
  if ! jq -e --arg mode "$mode" '
    ["products-api", "eligibility-api", "mortgage-api", "mortgages-web", "staff-web",
     "ca-pd-mortgage-products-api", "ca-pd-mortgage-eligibility-api", "ca-pd-mortgage-api",
     "ca-pd-mortgage-customer-web", "ca-pd-mortgage-staff-web"] as $names |
    . as $apps | type == "array" and all($names[]; . as $name |
      [$apps[] | select(.name == $name)] as $matches |
      ($matches | length <= 1) and all($matches[];
        .properties.template.scale.minReplicas == (if $mode == "warm" then 1 else 0 end) and
        .properties.template.scale.maxReplicas ==
          (if (["mortgages-web", "staff-web", "ca-pd-mortgage-customer-web", "ca-pd-mortgage-staff-web"] | index($name)) != null then
            (if $mode == "warm" then 2 else 1 end)
           else (if $mode == "warm" then 3 else 2 end) end)))
  ' <<< "$apps" >/dev/null; then
    echo "Existing web/API replica settings are inconsistent with $mode mode; inspect them before deployment." >&2
    return 1
  fi
}

mode_read() {
  local group mode
  group="$(mode_group)" || return 1
  mode="$(jq -r '.tags["pd-deployment-mode"] // ""' <<< "$group")"
  case "$mode" in
    cold|warm) ;;
    *)
      echo "The resource group has no valid pd-deployment-mode tag; inspect the deployment and follow the mode recovery guide." >&2
      return 1 ;;
  esac
  mode_check_apps "$mode" || return 1
  printf '%s\n' "$mode"
}

mode_initialize() {
  local group current apps count group_id
  case "${DEPLOYMENT_MODE:-}" in
    cold|warm) ;;
    *) echo "DEPLOYMENT_MODE must be cold or warm." >&2; return 1 ;;
  esac
  group="$(mode_group)" || return 1
  current="$(jq -r '.tags["pd-deployment-mode"] // ""' <<< "$group")"
  apps="$(az containerapp list --resource-group "$AZURE_RESOURCE_GROUP" --output json)" || return 1
  count="$(jq -er '
    if type != "array" then error("Invalid Container Apps listing")
    else [.[] | select(.name as $name |
      ["products-api", "eligibility-api", "mortgage-api", "mortgages-web", "staff-web",
       "notifications-worker", "outbox-publisher", "ca-pd-mortgage-products-api",
       "ca-pd-mortgage-eligibility-api", "ca-pd-mortgage-api", "ca-pd-mortgage-customer-web",
       "ca-pd-mortgage-staff-web", "ca-pd-mortgage-notifications", "ca-pd-mortgage-outbox-publisher"] | index($name))] | length end
  ' <<< "$apps")" || return 1
  if [[ "$count" != 0 && "$current" != "$DEPLOYMENT_MODE" ]]; then
    echo "Existing prototype apps do not have the selected saved mode; creation cannot switch an existing deployment." >&2
    return 1
  fi
  mode_check_apps "$DEPLOYMENT_MODE" || return 1
  if [[ "$current" != "$DEPLOYMENT_MODE" ]]; then
    group_id="$(jq -er '.id' <<< "$group")"
    az tag update --resource-id "$group_id" --operation merge \
      --tags "pd-deployment-mode=$DEPLOYMENT_MODE" --output none || return 1
    group="$(mode_group)" || return 1
    if [[ "$(jq -r '.tags["pd-deployment-mode"] // ""' <<< "$group")" != "$DEPLOYMENT_MODE" ]]; then
      echo "Could not verify the saved deployment mode; no apps were deployed." >&2
      return 1
    fi
  fi
}
