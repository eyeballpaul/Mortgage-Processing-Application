#!/usr/bin/env bash
set -euo pipefail
# Verify foundation stack ownership, no-op detection and migration-marker safety.
cd "$(dirname "$0")/../.."
dir="$(mktemp -d "${TMPDIR:-/tmp}/mortgage-foundation-test.XXXXXXXX")"
trap 'rm -f -- "$dir/az" "$dir/log" "$dir/output" "$dir/template.json" "$dir/parameters.json" "$dir/canonical.json" "$dir/migrated-sha"; rmdir "$dir"' EXIT

cat > "$dir/az" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$TEST_LOG"
case "$*" in
  "account show "*) echo sub ;;
  "group show "*) echo /subscriptions/sub/resourceGroups/rg ;;
  "stack group list "*) echo "${TEST_STACKS:-[]}" ;;
  "stack group show "*)
    if [[ -n "${STACK_MIGRATED_SHA:-}" && -f "$TEST_DIR/migrated-sha" ]]; then
      jq --arg sha "$STACK_MIGRATED_SHA" '.tags["pd-migrated-sha"] = $sha' <<< "$TEST_STACK"
    else
      echo "$TEST_STACK"
    fi
    ;;
  "stack group create "*)
    if [[ -n "${STACK_MIGRATED_SHA:-}" ]]; then
      printf '%s' "$STACK_MIGRATED_SHA" > "$TEST_DIR/migrated-sha"
    fi
    ;;
  "bicep build "*) cat "$TEST_DIR/template.json" ;;
  *) echo "Unexpected Azure command: $*" >&2; exit 1 ;;
esac
MOCK
chmod +x "$dir/az"
export PATH="$dir:$PATH" TEST_DIR="$dir" TEST_LOG="$dir/log"
export AZURE_SUBSCRIPTION_ID=sub AZURE_RESOURCE_GROUP=rg STACK_PARAMETERS="$dir/parameters.json"
cat > "$dir/template.json" <<'JSON'
{"resources":[{"type":"Microsoft.Network/virtualNetworks","name":"demo"}]}
JSON
cat > "$dir/parameters.json" <<'JSON'
{"parameters":{"createSqlServer":{"value":false},"deployAlerts":{"value":true}}}
JSON
jq -cS '.parameters' "$STACK_PARAMETERS" > "$dir/canonical.json"
fingerprint="$(cat "$dir/template.json" "$dir/canonical.json" | openssl dgst -sha256 | awk '{print $NF}')"
group=/subscriptions/sub/resourceGroups/rg
# Build the mock stack object used to test ownership and fingerprint handling.
stack_json() {
  jq -cn --arg group "$group" --arg resource "$1" --arg fingerprint "$2" \
    '{id:($group + "/providers/Microsoft.Resources/deploymentStacks/pd-foundation"),
      tags:{"pd-owner":"mortgage-prototype","pd-target":"foundation","pd-template-sha":$fingerprint},
      resources:[{status:"managed",id:$resource}]}'
}
export TEST_STACK
TEST_STACK="$(stack_json "$group/providers/Microsoft.Network/virtualNetworks/demo" "$fingerprint")"

# Require explicit authorization to initialize stack ownership over existing resources.
: > "$TEST_LOG"
if bash infra/deployment/foundation-stack.sh > "$dir/output" 2>&1; then
  echo "An uninitialized foundation was accepted." >&2; exit 1
fi
if grep -q '^stack group create ' "$TEST_LOG"; then echo "An unplanned foundation was created." >&2; exit 1; fi

# Stable inputs are a no-op; an approved migration fingerprint is stored on the stack.
: > "$TEST_LOG"
ALLOW_CREATE=true bash infra/deployment/foundation-stack.sh > "$dir/output"
grep -q '^stack group create .*--action-on-unmanage deleteResources' "$TEST_LOG"

# Reject unrelated resources, out-of-scope IDs and malformed migration markers.
: > "$TEST_LOG"
TEST_STACKS='[{"name":"pd-foundation"}]' bash infra/deployment/foundation-stack.sh > "$dir/output"
if grep -q '^stack group create ' "$TEST_LOG"; then echo "An unchanged foundation was reapplied." >&2; exit 1; fi

: > "$TEST_LOG"
TEST_STACKS='[{"name":"pd-foundation"}]' STACK_MIGRATED_SHA="$fingerprint" \
  bash infra/deployment/foundation-stack.sh > "$dir/output"
grep -q "^stack group create .*pd-migrated-sha=$fingerprint" "$TEST_LOG"

: > "$TEST_LOG"
TEST_STACKS='[{"name":"pd-foundation"}]' STACK_MIGRATED_SHA="$fingerprint" \
  bash infra/deployment/foundation-stack.sh > "$dir/output"
if grep -q '^stack group create ' "$TEST_LOG"; then
  echo "An unchanged migration marker reapplied the foundation." >&2; exit 1
fi

: > "$TEST_LOG"
TEST_STACKS='[{"name":"pd-foundation"}]' \
  TEST_STACK="$(stack_json "$group/providers/Microsoft.Network/virtualNetworks/demo" "different")" \
  bash infra/deployment/foundation-stack.sh > "$dir/output"
grep -q '^stack group create .*--action-on-unmanage deleteResources' "$TEST_LOG"

: > "$TEST_LOG"
if TEST_STACKS='[{"name":"pd-foundation"}]' \
  TEST_STACK="$(stack_json "$group/providers/Microsoft.App/containerApps/other" "$fingerprint")" \
  bash infra/deployment/foundation-stack.sh > "$dir/output" 2>&1; then
  echo "A foundation stack owning an app was accepted." >&2; exit 1
fi
if grep -q '^stack group create ' "$TEST_LOG"; then echo "An unsafe foundation was applied." >&2; exit 1; fi

: > "$TEST_LOG"
if TEST_STACKS='[{"name":"pd-foundation"}]' \
  TEST_STACK="$(stack_json "/subscriptions/other/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/demo" "$fingerprint")" \
  bash infra/deployment/foundation-stack.sh > "$dir/output" 2>&1; then
  echo "An out-of-scope resource was accepted." >&2; exit 1
fi
if grep -q '^stack group create ' "$TEST_LOG"; then echo "An out-of-scope stack was applied." >&2; exit 1; fi

: > "$TEST_LOG"
if TEST_STACKS='[{"name":"pd-foundation"}]' STACK_MIGRATED_SHA=invalid \
  bash infra/deployment/foundation-stack.sh > "$dir/output" 2>&1; then
  echo "An invalid migration marker was accepted." >&2; exit 1
fi
if grep -q '^stack group create ' "$TEST_LOG"; then echo "An invalid migration marker was applied." >&2; exit 1; fi

# The shared foundation template must never take ownership of application workloads.
jq '.resources += [{"type":"Microsoft.App/containerApps","name":"unexpected"}]' "$dir/template.json" > "$dir/output"
mv "$dir/output" "$dir/template.json"
: > "$TEST_LOG"
if TEST_STACKS='[{"name":"pd-foundation"}]' bash infra/deployment/foundation-stack.sh > "$dir/output" 2>&1; then
  echo "An application in the foundation template was accepted." >&2; exit 1
fi
if grep -q '^stack group create ' "$TEST_LOG"; then echo "An unsafe template was applied." >&2; exit 1; fi
echo "Foundation stack tests passed."
