#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."

dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-mode-test.XXXXXXXX")"
trap 'rm -f -- "$dir/az" "$dir/group" "$dir/apps" "$dir/log" "$dir/output" "$dir/next"; rmdir "$dir"' EXIT

cat > "$dir/az" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$TEST_DIR/log"
case "$*" in
  "account show --query id --output tsv") echo "${TEST_ACCOUNT:-sub}" ;;
  "group show --name rg --output json") cat "$TEST_DIR/group" ;;
  "containerapp list --resource-group rg --output json") cat "$TEST_DIR/apps" ;;
  "tag update --resource-id /subscriptions/sub/resourceGroups/rg --operation merge "*)
    for arg in "$@"; do
      case "$arg" in pd-deployment-mode=*) mode="${arg#*=}" ;; esac
    done
    jq --arg mode "$mode" '.tags["pd-deployment-mode"] = $mode' "$TEST_DIR/group" > "$TEST_DIR/next"
    mv "$TEST_DIR/next" "$TEST_DIR/group" ;;
  *) echo "Unexpected Azure command: $*" >&2; exit 1 ;;
esac
MOCK
chmod +x "$dir/az"
export TEST_DIR="$dir" PATH="$dir:$PATH" AZURE_SUBSCRIPTION_ID=sub AZURE_RESOURCE_GROUP=rg
source infra/deployment/mode-state.sh

echo '{"id":"/subscriptions/sub/resourceGroups/rg","tags":{"owner":"keep"}}' > "$dir/group"
echo '[]' > "$dir/apps"
for mode in cold warm; do
  DEPLOYMENT_MODE="$mode" mode_initialize
  [[ "$(mode_read)" == "$mode" ]]
  jq -e --arg mode "$mode" '.tags.owner == "keep" and .tags["pd-deployment-mode"] == $mode' "$dir/group" >/dev/null
done

# Existing apps must match the saved mode; a creation retry cannot switch them.
jq -n '[["products-api",3],["eligibility-api",3],["mortgage-api",3],["mortgages-web",2],["staff-web",2]] |
  map({name:.[0],properties:{template:{scale:{minReplicas:1,maxReplicas:.[1]}}}})' > "$dir/apps"
[[ "$(mode_read)" == warm ]]
: > "$dir/log"
if DEPLOYMENT_MODE=cold mode_initialize > "$dir/output" 2>&1; then
  echo "Creation changed the mode of an existing prototype." >&2; exit 1
fi
if grep -q '^tag update ' "$dir/log"; then
  echo "Creation modified the saved mode before refusing." >&2; exit 1
fi
DEPLOYMENT_MODE=warm mode_initialize

jq -n '[["ca-pd-mortgage-products-api",3],["ca-pd-mortgage-eligibility-api",3],
  ["ca-pd-mortgage-api",3],["ca-pd-mortgage-customer-web",2],["ca-pd-mortgage-staff-web",2]] |
  map({name:.[0],properties:{template:{scale:{minReplicas:1,maxReplicas:.[1]}}}})' > "$dir/apps"
[[ "$(mode_read)" == warm ]]
if DEPLOYMENT_MODE=cold mode_initialize > "$dir/output" 2>&1; then
  echo "Creation changed the mode of the pd-mortgage apps." >&2; exit 1
fi

jq '.[0].properties.template.scale.minReplicas = 0' "$dir/apps" > "$dir/next"
mv "$dir/next" "$dir/apps"
if mode_read > "$dir/output" 2>&1; then
  echo "Mixed replica modes were accepted." >&2; exit 1
fi
grep -q 'inconsistent with warm mode' "$dir/output"

echo '[]' > "$dir/apps"
jq 'del(.tags["pd-deployment-mode"])' "$dir/group" > "$dir/next"
mv "$dir/next" "$dir/group"
if mode_read > "$dir/output" 2>&1; then
  echo "A missing saved mode was accepted." >&2; exit 1
fi
grep -q 'no valid pd-deployment-mode tag' "$dir/output"

# Do not assign a mode to an existing pre-tag deployment without operator review.
echo '[{"name":"notifications-worker"}]' > "$dir/apps"
if DEPLOYMENT_MODE=cold mode_initialize > "$dir/output" 2>&1; then
  echo "An unverified existing deployment was adopted." >&2; exit 1
fi
if TEST_ACCOUNT=other mode_read > "$dir/output" 2>&1; then
  echo "A different subscription was accepted." >&2; exit 1
fi

echo "Deployment mode state tests passed."
