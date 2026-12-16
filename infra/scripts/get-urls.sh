#!/bin/bash
# Print the public customer and staff URLs for a deployed prototype.
# Usage: ./get-urls.sh [resource-group]
# Optional second argument selects the deployment whose outputs to read.
# Default resource group: mortgage-demo-rg

# Read optional resource-group and deployment overrides.
# Capture the validated RESOURCE GROUP for subsequent deployed prototype URL lookup steps.
RESOURCE_GROUP="${1:-mortgage-demo-rg}"
# Capture the validated DEPLOYMENT NAME for subsequent deployed prototype URL lookup steps.
DEPLOYMENT_NAME="${2:-main}"

# Provide the operator with status or guidance for deployed prototype URL lookup.
echo "🔗 Application URLs"
# Provide the operator with status or guidance for deployed prototype URL lookup.
echo "=================="
# Provide the operator with status or guidance for deployed prototype URL lookup.
echo ""

# Gate deployed prototype URL lookup on the prerequisite expressed in this condition.
if ! az group exists --name "$RESOURCE_GROUP" -o tsv | grep -q "true"; then
  # Provide the operator with status or guidance for deployed prototype URL lookup.
  echo "❌ Resource group '$RESOURCE_GROUP' does not exist"
  # Stop deployed prototype URL lookup when the current validation or operation cannot safely continue.
  exit 1
fi

# Prefer outputs from the selected ARM deployment.
# Gate deployed prototype URL lookup on the prerequisite expressed in this condition.
if az deployment group show -n "$DEPLOYMENT_NAME" -g "$RESOURCE_GROUP" &>/dev/null; then
  # Provide the operator with status or guidance for deployed prototype URL lookup.
  echo "✅ Retrieving URLs from deployment..."
  # Provide the operator with status or guidance for deployed prototype URL lookup.
  echo ""
  
  # Capture the validated CUSTOMER URL for subsequent deployed prototype URL lookup steps.
  CUSTOMER_URL=$(az deployment group show -n "$DEPLOYMENT_NAME" -g "$RESOURCE_GROUP" --query 'properties.outputs.mortgagesWebUrl.value' -o tsv)
  # Capture the validated STAFF URL for subsequent deployed prototype URL lookup steps.
  STAFF_URL=$(az deployment group show -n "$DEPLOYMENT_NAME" -g "$RESOURCE_GROUP" --query 'properties.outputs.staffWebUrl.value' -o tsv)
  
  # Gate deployed prototype URL lookup on the prerequisite expressed in this condition.
  if [ -n "$CUSTOMER_URL" ] && [ "$CUSTOMER_URL" != "null" ]; then
    # Provide the operator with status or guidance for deployed prototype URL lookup.
    echo "👤 Customer App:"
    # Provide the operator with status or guidance for deployed prototype URL lookup.
    echo "   https://$CUSTOMER_URL"
  # Handle the fallback path when the preceding prerequisite did not pass.
  else
    # Provide the operator with status or guidance for deployed prototype URL lookup.
    echo "⚠️  Customer App URL not available"
  fi
  
  # Gate deployed prototype URL lookup on the prerequisite expressed in this condition.
  if [ -n "$STAFF_URL" ] && [ "$STAFF_URL" != "null" ]; then
    # Provide the operator with status or guidance for deployed prototype URL lookup.
    echo ""
    # Provide the operator with status or guidance for deployed prototype URL lookup.
    echo "👨‍💼 Staff App:"
    # Provide the operator with status or guidance for deployed prototype URL lookup.
    echo "   https://$STAFF_URL"
  # Handle the fallback path when the preceding prerequisite did not pass.
  else
    # Provide the operator with status or guidance for deployed prototype URL lookup.
    echo "⚠️  Staff App URL not available"
  fi
# Handle the fallback path when the preceding prerequisite did not pass.
else
  # Fall back to the currently deployed Container App ingress hostnames.
  # Provide the operator with status or guidance for deployed prototype URL lookup.
  echo "⚠️  Deployment '$DEPLOYMENT_NAME' not found in resource group '$RESOURCE_GROUP'"
  # Provide the operator with status or guidance for deployed prototype URL lookup.
  echo ""
  # Provide the operator with status or guidance for deployed prototype URL lookup.
  echo "Trying to retrieve URLs from Container Apps directly..."
  # Provide the operator with status or guidance for deployed prototype URL lookup.
  echo ""
  
  # Capture the validated CUSTOMER URL for subsequent deployed prototype URL lookup steps.
  CUSTOMER_URL=$(az containerapp show -g "$RESOURCE_GROUP" -n "ca-pd-mortgage-customer-web" --query 'properties.configuration.ingress.fqdn' -o tsv 2>/dev/null || echo "")
  # Capture the validated STAFF URL for subsequent deployed prototype URL lookup steps.
  STAFF_URL=$(az containerapp show -g "$RESOURCE_GROUP" -n "ca-pd-mortgage-staff-web" --query 'properties.configuration.ingress.fqdn' -o tsv 2>/dev/null || echo "")
  
  # Gate deployed prototype URL lookup on the prerequisite expressed in this condition.
  if [ -n "$CUSTOMER_URL" ]; then
    # Provide the operator with status or guidance for deployed prototype URL lookup.
    echo "👤 Customer App:"
    # Provide the operator with status or guidance for deployed prototype URL lookup.
    echo "   https://$CUSTOMER_URL"
  fi
  
  # Gate deployed prototype URL lookup on the prerequisite expressed in this condition.
  if [ -n "$STAFF_URL" ]; then
    # Provide the operator with status or guidance for deployed prototype URL lookup.
    echo ""
    # Provide the operator with status or guidance for deployed prototype URL lookup.
    echo "👨‍💼 Staff App:"
    # Provide the operator with status or guidance for deployed prototype URL lookup.
    echo "   https://$STAFF_URL"
  fi
  
  # Gate deployed prototype URL lookup on the prerequisite expressed in this condition.
  if [ -z "$CUSTOMER_URL" ] && [ -z "$STAFF_URL" ]; then
    # Provide the operator with status or guidance for deployed prototype URL lookup.
    echo "❌ Could not find application URLs"
    # Provide the operator with status or guidance for deployed prototype URL lookup.
    echo ""
    # Provide the operator with status or guidance for deployed prototype URL lookup.
    echo "This might mean:"
    # Provide the operator with status or guidance for deployed prototype URL lookup.
    echo "  1. Apps haven't finished deploying"
    # Provide the operator with status or guidance for deployed prototype URL lookup.
    echo "  2. Apps have not finished deploying or are not running"
    # Provide the operator with status or guidance for deployed prototype URL lookup.
    echo "  3. Container App endpoints are not configured as public"
  fi
fi

# Provide the operator with status or guidance for deployed prototype URL lookup.
echo ""
# Provide the operator with status or guidance for deployed prototype URL lookup.
echo "=================="
