#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

for command in az gh jq; do
  if ! command -v "$command" >/dev/null 2>&1; then
    echo "Missing required command: $command" >&2
    exit 1
  fi
done

echo "Configure the optional retained Resend vault for the prototype."
echo "Use a signed-in Azure role administrator and GitHub repository administrator."
read -r -p "GitHub repository (owner/name): " repo
if [[ ! "$repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
  echo "Invalid GitHub repository." >&2
  exit 1
fi
gh auth status --hostname github.com
gh repo view "$repo" --json nameWithOwner --jq .nameWithOwner >/dev/null
variables="$(gh variable list --repo "$repo" --json name,value)"
if ! jq -e 'type == "array"' <<< "$variables" >/dev/null; then
  echo "Could not read repository variables." >&2
  exit 1
fi
variable() {
  jq -r --arg name "$1" '[.[] | select(.name == $name) | .value] | if length == 1 then .[0] else "" end' <<< "$variables"
}
subscription="$(az account show --query id --output tsv)"
tenant="$(az account show --query tenantId --output tsv)"
group="$(variable AZURE_RESOURCE_GROUP)"
if [[ -z "$group" || "$subscription" != "$(variable AZURE_SUBSCRIPTION_ID)" ||
      "$tenant" != "$(variable AZURE_TENANT_ID)" ]]; then
  echo "Selected Azure subscription and tenant must match the repository settings; complete prototype setup first." >&2
  exit 1
fi
group_id="$(az group show --name "$group" --query id --output tsv)"
expected_group="/subscriptions/$subscription/resourceGroups/$group"
if ! jq -en --arg actual "$group_id" --arg expected "$expected_group" \
  '($actual | ascii_downcase) == ($expected | ascii_downcase)' >/dev/null; then
  echo "The prototype resource group could not be verified." >&2
  exit 1
fi
worker="$(az identity show --resource-group "$group" --name mortgage-demo-env-notifications --query principalId --output tsv)"
operator="$(az ad signed-in-user show --query id --output tsv)"
for principal in "$worker" "$operator"; do
  if [[ ! "$principal" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
    echo "A notification or signed-in user principal ID is invalid." >&2
    exit 1
  fi
done

existing_name="$(variable RESEND_VAULT_NAME)"
read -r -p "Dedicated Key Vault name${existing_name:+ [$existing_name]}: " vault
vault="${vault:-$existing_name}"
if [[ ! "$vault" =~ ^[a-zA-Z0-9][a-zA-Z0-9-]{1,22}[a-zA-Z0-9]$ || "$vault" == *--* ]]; then
  echo "Invalid Key Vault name." >&2
  exit 1
fi
if [[ -n "$existing_name" ]] && ! jq -en --arg existing "$existing_name" --arg vault "$vault" \
  '($existing | ascii_downcase) == ($vault | ascii_downcase)' >/dev/null; then
  echo "The repository already names another Resend vault. Review its configuration before changing it." >&2
  exit 1
fi
read -r -p "Email address associated with your Resend account: " recipient
if [[ ! "$recipient" =~ ^[^[:space:]@]+@[^[:space:]@]+$ ]]; then
  echo "Enter a single valid demo inbox address." >&2
  exit 1
fi
current_limit="$(variable RESEND_DAILY_LIMIT)"
current_limit="${current_limit:-10}"
read -r -p "Daily provider attempt limit [$current_limit]: " limit
limit="${limit:-$current_limit}"
if [[ ! "$limit" =~ ^([1-9][0-9]?|100)$ ]]; then
  echo "The daily limit must be an integer from 1 to 100." >&2
  exit 1
fi

vault_id="$group_id/providers/Microsoft.KeyVault/vaults/$vault"
resources="$(az resource list --resource-group "$group" --resource-type Microsoft.KeyVault/vaults --output json)"
if ! jq -e 'type == "array"' <<< "$resources" >/dev/null; then
  echo "Could not verify the vault inventory." >&2
  exit 1
fi
matches="$(jq --arg name "$vault" '[.[] | select((.name | ascii_downcase) == ($name | ascii_downcase))] | length' <<< "$resources")"
if [[ "$matches" != 0 && "$matches" != 1 ]]; then
  echo "Vault inventory is ambiguous." >&2
  exit 1
fi
if [[ "$matches" == 1 ]] && ! jq -e --arg id "$vault_id" --arg name "$vault" '
  any(.[]; (.name | ascii_downcase) == ($name | ascii_downcase) and
    (.id | ascii_downcase) == ($id | ascii_downcase) and
    .tags.application == "pd-mortgages-demo" and .tags.managedBy == "bicep")
' <<< "$resources" >/dev/null; then
  echo "The existing vault is not the recognized prototype vault; it will not be changed." >&2
  exit 1
fi
if [[ "$matches" == 0 ]]; then
  deleted="$(az keyvault list-deleted --resource-type vault --output json)"
  if ! jq -e 'type == "array"' <<< "$deleted" >/dev/null; then
    echo "Could not verify soft-deleted vaults." >&2
    exit 1
  fi
  if jq -e --arg name "$vault" 'any(.[]; (.name | ascii_downcase) == ($name | ascii_downcase))' <<< "$deleted" >/dev/null; then
    echo "A soft-deleted vault has this name. Review and recover it explicitly before retrying." >&2
    exit 1
  fi
fi

echo "Subscription: $subscription"
echo "Resource group: $group"
echo "GitHub repository: $repo"
echo "Vault: $vault (retained after normal prototype deletion)"
echo "Sender: onboarding@resend.dev; recipient: the account address supplied above."
echo "This grants the signed-in user Key Vault Secrets Officer and the worker Key Vault Secrets User at this vault."
echo "It enables Resend in repository settings; the next create or reconciliation applies it."
read -r -p "Proceed? Type yes: " confirm
if [[ "$confirm" != yes ]]; then
  echo "Setup cancelled."
  exit 1
fi

if [[ "$matches" == 0 ]]; then
  az deployment group create --resource-group "$group" --template-file infra/resend-vault.bicep \
    --parameters vaultName="$vault" --output none
fi
details="$(az keyvault show --name "$vault" --resource-group "$group" --output json)"
if ! jq -e --arg id "$vault_id" --arg tenant "$tenant" '
  (.id | ascii_downcase) == ($id | ascii_downcase) and
  .tags.application == "pd-mortgages-demo" and .tags.managedBy == "bicep" and
  (.properties.tenantId | ascii_downcase) == ($tenant | ascii_downcase) and
  .properties.enableRbacAuthorization == true and .properties.sku.name == "standard"
' <<< "$details" >/dev/null; then
  echo "The vault identity, tags, tenant, SKU or RBAC settings do not match the prototype; inspect it before retrying." >&2
  exit 1
fi

ensure_role() {
  local principal="$1" principal_type="$2" role="$3" assignments
  assignments="$(az role assignment list --assignee-object-id "$principal" --scope "$vault_id" --output json)"
  if ! jq -e 'type == "array"' <<< "$assignments" >/dev/null; then
    echo "Could not verify vault role assignments." >&2
    exit 1
  fi
  if ! jq -e --arg principal "$principal" --arg scope "$vault_id" --arg role "$role" '
    any(.[]; (.principalId | ascii_downcase) == ($principal | ascii_downcase) and
      (.scope | ascii_downcase) == ($scope | ascii_downcase) and
      (.roleDefinitionId | ascii_downcase | endswith("/" + $role)) and
      (.condition == null or .condition == ""))
  ' <<< "$assignments" >/dev/null; then
    az role assignment create --assignee-object-id "$principal" --assignee-principal-type "$principal_type" \
      --role "$role" --scope "$vault_id" --output none
  fi
}
ensure_role "$operator" User b86a8fe4-44ce-4948-aee5-eccb2c155cd7
ensure_role "$worker" ServicePrincipal 4633458b-17de-408a-b874-0445c86b69e6

# Role propagation can take time; the final attempt reports the actual Azure error.
for attempt in 1 2 3 4 5 6; do
  if az keyvault secret list --vault-name "$vault" --output json > /dev/null 2>&1; then
    break
  fi
  if [[ "$attempt" == 6 ]]; then
    echo "Vault secret access is not ready. Inspect the error and retry setup after permissions propagate." >&2
    az keyvault secret list --vault-name "$vault" --output none
    exit 1
  fi
  sleep 10
done
secrets="$(az keyvault secret list --vault-name "$vault" --output json)"
if ! jq -e 'type == "array"' <<< "$secrets" >/dev/null; then
  echo "Could not verify the vault secret inventory." >&2
  exit 1
fi
replace=yes
if jq -e 'any(.[]; (.id | split("/") | last) == "resend-api-key")' <<< "$secrets" >/dev/null; then
  read -r -p "A Resend key already exists. Replace it with a new version? Type yes to replace: " replace
fi
if [[ "$replace" == yes ]]; then
  umask 077
  secret_file="$(mktemp "${TMPDIR:-/tmp}/mortgage-resend-key.XXXXXXXX")"
  trap 'rm -f -- "$secret_file"' EXIT
  read -r -s -p "Paste the sending-only Resend API key: " key
  echo
  if [[ -z "$key" ]]; then
    echo "The Resend API key must not be empty." >&2
    exit 1
  fi
  printf '%s' "$key" > "$secret_file"
  unset key
  az keyvault secret set --vault-name "$vault" --name resend-api-key --file "$secret_file" --output none
  rm -f -- "$secret_file"
  trap - EXIT
fi

printf '%s' "$recipient" | gh secret set RESEND_RECIPIENT --repo "$repo"
unset recipient
gh variable set RESEND_VAULT_NAME --repo "$repo" --body "$vault"
gh variable set RESEND_FROM --repo "$repo" --body onboarding@resend.dev
gh variable set RESEND_DAILY_LIMIT --repo "$repo" --body "$limit"
gh variable set NOTIFICATIONS_MODE --repo "$repo" --body resend
echo "Resend setup is ready. Run Create prototype - cold or Create prototype - warm, or Deploy prototype changes for an existing deployment."
echo "Test with fictional data and check the Resend account inbox; provider acceptance is not delivery."
