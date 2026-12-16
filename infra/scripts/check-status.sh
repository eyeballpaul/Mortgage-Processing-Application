#!/bin/bash
# Show a snapshot of the original prototype apps and selected Azure resources.
# Usage: ./check-status.sh [resource-group]
# Default resource group: mortgage-demo-rg

# This helper reports resource state only; it does not calculate or predict charges.
# Perform the next required step in deployed prototype health check.
set -e

# Capture the validated RESOURCE GROUP for subsequent deployed prototype health check steps.
RESOURCE_GROUP="${1:-mortgage-demo-rg}"

# Provide the operator with status or guidance for deployed prototype health check.
echo "📊 Deployment Status Report"
# Provide the operator with status or guidance for deployed prototype health check.
echo "=========================="
# Provide the operator with status or guidance for deployed prototype health check.
echo ""

# Require an existing group before querying its resources.
# Gate deployed prototype health check on the prerequisite expressed in this condition.
if ! az group exists --name "$RESOURCE_GROUP" -o tsv | grep -q "true"; then
  # Provide the operator with status or guidance for deployed prototype health check.
  echo "❌ Resource group '$RESOURCE_GROUP' does not exist"
  # Stop deployed prototype health check when the current validation or operation cannot safely continue.
  exit 1
fi

# Provide the operator with status or guidance for deployed prototype health check.
echo "Resource Group: $RESOURCE_GROUP"
# Provide the operator with status or guidance for deployed prototype health check.
echo ""

# Report configured minimum replicas and provisioning state for the listed apps.
# Provide the operator with status or guidance for deployed prototype health check.
echo "🐳 Container Apps Status:"
# Capture the validated APPS for subsequent deployed prototype health check steps.
APPS=("ca-pd-mortgage-customer-web" "ca-pd-mortgage-staff-web" "ca-pd-mortgage-api" "ca-pd-mortgage-products-api" "ca-pd-mortgage-eligibility-api" "ca-pd-mortgage-notifications" "ca-pd-mortgage-outbox-publisher")
# Capture the validated TOTAL REPLICAS for subsequent deployed prototype health check steps.
TOTAL_REPLICAS=0

# Apply the deployed prototype health check step to every item in the declared set.
for app in "${APPS[@]}"; do
  # Gate deployed prototype health check on the prerequisite expressed in this condition.
  if az containerapp exists --resource-group "$RESOURCE_GROUP" --name "$app" -o tsv | grep -q "true"; then
    # Capture the validated PROVISIONING STATE for subsequent deployed prototype health check steps.
    PROVISIONING_STATE=$(az containerapp show -g "$RESOURCE_GROUP" -n "$app" --query 'properties.provisioningState' -o tsv)
    # Capture the validated REPLICAS for subsequent deployed prototype health check steps.
    REPLICAS=$(az containerapp show -g "$RESOURCE_GROUP" -n "$app" --query 'properties.template.scale.minReplicas' -o tsv)
    # Capture the validated TOTAL REPLICAS for subsequent deployed prototype health check steps.
    TOTAL_REPLICAS=$((TOTAL_REPLICAS + REPLICAS))
    # Capture the validated STATUS ICON for subsequent deployed prototype health check steps.
    STATUS_ICON="✅"
    # Gate deployed prototype health check on the prerequisite expressed in this condition.
    if [ "$REPLICAS" = "0" ]; then
      # Capture the validated STATUS ICON for subsequent deployed prototype health check steps.
      STATUS_ICON="⏸️ "
    fi
    # Provide the operator with status or guidance for deployed prototype health check.
    echo "  $STATUS_ICON $app: $REPLICAS replica(s) [$PROVISIONING_STATE]"
  # Handle the fallback path when the preceding prerequisite did not pass.
  else
    # Provide the operator with status or guidance for deployed prototype health check.
    echo "  ❌ $app: Not found"
  fi
done

# Provide the operator with status or guidance for deployed prototype health check.
echo ""

# Report the state and edition of the original prototype SQL databases.
# Provide the operator with status or guidance for deployed prototype health check.
echo "🗄️  SQL Database Status:"
# Gate deployed prototype health check on the prerequisite expressed in this condition.
if az sql server list -g "$RESOURCE_GROUP" --query '[0].name' -o tsv 2>/dev/null | grep -q .; then
  # Capture the validated SQL SERVER for subsequent deployed prototype health check steps.
  SQL_SERVER=$(az sql server list -g "$RESOURCE_GROUP" --query '[0].name' -o tsv)
  # Provide the operator with status or guidance for deployed prototype health check.
  echo "  SQL Server: $SQL_SERVER"
  
  # Apply the deployed prototype health check step to every item in the declared set.
  for db in sqldb-mortgages sqldb-products sqldb-customer-sessions sqldb-notifications; do
    # Gate deployed prototype health check on the prerequisite expressed in this condition.
    if az sql db exists --resource-group "$RESOURCE_GROUP" --server "$SQL_SERVER" --name "$db" -o tsv 2>/dev/null | grep -q "true"; then
      # Capture the validated DB STATE for subsequent deployed prototype health check steps.
      DB_STATE=$(az sql db show -g "$RESOURCE_GROUP" -s "$SQL_SERVER" -n "$db" --query 'state' -o tsv)
      # Capture the validated DB EDITION for subsequent deployed prototype health check steps.
      DB_EDITION=$(az sql db show -g "$RESOURCE_GROUP" -s "$SQL_SERVER" -n "$db" --query 'edition' -o tsv)
      # Capture the validated DB STATUS for subsequent deployed prototype health check steps.
      DB_STATUS="✅"
      # Gate deployed prototype health check on the prerequisite expressed in this condition.
      if [ "$DB_STATE" = "Paused" ]; then
        # Capture the validated DB STATUS for subsequent deployed prototype health check steps.
        DB_STATUS="⏸️ "
      fi
      # Provide the operator with status or guidance for deployed prototype health check.
      echo "    $DB_STATUS $db [$DB_STATE, $DB_EDITION]"
    fi
  done
# Handle the fallback path when the preceding prerequisite did not pass.
else
  # Provide the operator with status or guidance for deployed prototype health check.
  echo "  ⚠️  No SQL Server found"
fi

# Provide the operator with status or guidance for deployed prototype health check.
echo ""

# Report the first storage account's SKU tier, when present.
# Provide the operator with status or guidance for deployed prototype health check.
echo "📦 Storage Account Status:"
# Capture the validated STORAGE for subsequent deployed prototype health check steps.
STORAGE=$(az storage account list -g "$RESOURCE_GROUP" --query '[0].name' -o tsv)
# Gate deployed prototype health check on the prerequisite expressed in this condition.
if [ -n "$STORAGE" ]; then
  # Capture the validated TIER for subsequent deployed prototype health check steps.
  TIER=$(az storage account show -g "$RESOURCE_GROUP" -n "$STORAGE" --query 'sku.tier' -o tsv)
  # Provide the operator with status or guidance for deployed prototype health check.
  echo "  ✅ $STORAGE [$TIER]"
# Handle the fallback path when the preceding prerequisite did not pass.
else
  # Provide the operator with status or guidance for deployed prototype health check.
  echo "  ⚠️  No storage account found"
fi

# Provide the operator with status or guidance for deployed prototype health check.
echo ""

# Report the first Container Registry's SKU, when present.
# Provide the operator with status or guidance for deployed prototype health check.
echo "📮 Container Registry Status:"
# Capture the validated ACR for subsequent deployed prototype health check steps.
ACR=$(az acr list -g "$RESOURCE_GROUP" --query '[0].name' -o tsv)
# Gate deployed prototype health check on the prerequisite expressed in this condition.
if [ -n "$ACR" ]; then
  # Capture the validated ACR SKU for subsequent deployed prototype health check steps.
  ACR_SKU=$(az acr show -g "$RESOURCE_GROUP" -n "$ACR" --query 'sku.name' -o tsv)
  # Provide the operator with status or guidance for deployed prototype health check.
  echo "  ✅ $ACR [$ACR_SKU]"
# Handle the fallback path when the preceding prerequisite did not pass.
else
  # Provide the operator with status or guidance for deployed prototype health check.
  echo "  ⚠️  No container registry found"
fi

# Provide the operator with status or guidance for deployed prototype health check.
echo ""

# Provide the operator with status or guidance for deployed prototype health check.
echo ""
# Provide the operator with status or guidance for deployed prototype health check.
echo "=========================="
