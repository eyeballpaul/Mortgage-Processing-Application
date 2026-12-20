#!/usr/bin/env bash
set -euo pipefail

with_servicebus=false
with_browser=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --with-servicebus) with_servicebus=true ;;
    --with-browser) with_browser=true ;;
    *) echo "Usage: bash infra/tests/run-sql-integration.sh [--with-servicebus] [--with-browser]" >&2; exit 2 ;;
  esac
  shift
done

export MSSQL_SA_PASSWORD="SqlTest!$(openssl rand -hex 24)"
if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
  echo "::add-mask::$MSSQL_SA_PASSWORD"
fi

container_id=''
emulator_id=''
network_id=''
cleanup() {
  local status=$?
  if [[ -n "$emulator_id" ]] && ! docker rm --force "$emulator_id" >/dev/null; then
    echo "Failed to remove disposable Service Bus emulator." >&2
    status=1
  fi
  if [[ -n "$container_id" ]] && ! docker rm --force "$container_id" >/dev/null; then
    echo "Failed to remove disposable SQL Server." >&2
    status=1
  fi
  if [[ -n "$network_id" ]] && ! docker network rm "$network_id" >/dev/null; then
    echo "Failed to remove disposable test network." >&2
    status=1
  fi
  exit "$status"
}
trap cleanup EXIT

set -- --detach
if [[ "$with_servicebus" == "true" ]]; then
  network_id=$(docker network create "mortgage-integration-$(openssl rand -hex 12)")
  set -- "$@" --network "$network_id" --network-alias sql
fi

container_id=$(docker run "$@" \
  --publish 127.0.0.1::1433 \
  --env ACCEPT_EULA=Y \
  --env MSSQL_SA_PASSWORD \
  mcr.microsoft.com/mssql/server@sha256:aa8b3d8c1fcfbc2613c30c9f47df4cdb83cca7d1af3793809be23d9268dc8aff)

address=$(docker port "$container_id" 1433/tcp)
if [[ ! "$address" =~ ^127\.0\.0\.1:([0-9]+)$ ]]; then
  echo "SQL Server was not published exclusively on IPv4 loopback: $address" >&2
  exit 1
fi
port="${BASH_REMATCH[1]}"

ready=false
for ((attempt = 1; attempt <= 90; attempt++)); do
  if docker exec --env SQLCMDPASSWORD="$MSSQL_SA_PASSWORD" "$container_id" \
    /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -l 2 -b -Q "SELECT 1" >/dev/null 2>&1; then
    ready=true
    break
  fi
  if [[ "$(docker inspect --format '{{.State.Running}}' "$container_id")" != "true" ]]; then
    break
  fi
  sleep 2
done

if [[ "$ready" != "true" ]]; then
  echo "Disposable SQL Server did not become ready." >&2
  docker logs "$container_id" >&2
  exit 1
fi

export MORTGAGE_TEST_SQL_CONNECTION="Server=127.0.0.1,$port;User ID=sa;Password=$MSSQL_SA_PASSWORD;Encrypt=True;TrustServerCertificate=True"
dotnet test --project PD.Mortgages.Tests/PD.Mortgages.Tests.csproj \
  --configuration Release --no-build --no-restore \
  --filter-trait "Category=SqlServer" --fail-skips on --zero-tests-policy strict

if [[ "$with_browser" == "true" ]]; then
  export E2E_SIMULATED_SQL=true
  export E2E_SQL_CONNECTION="Server=127.0.0.1,$port;Database=mortgage_browser_test_$(openssl rand -hex 16);User ID=sa;Password=$MSSQL_SA_PASSWORD;Encrypt=True;TrustServerCertificate=True"
  dotnet test --project tests/PD.Mortgages.E2E.Tests/PD.Mortgages.E2E.Tests.csproj \
    --configuration Release --no-build --no-restore \
    --filter-trait 'Category=SqlBrowser' --fail-skips on --zero-tests-policy strict
fi

if [[ "$with_servicebus" == "true" ]]; then
  script_dir=$(cd "$(dirname "$0")" && pwd)
  emulator_id=$(docker run --detach \
    --network "$network_id" \
    --publish 127.0.0.1::5672 \
    --publish 127.0.0.1::5300 \
    --mount "type=bind,source=$script_dir/servicebus-emulator-config.json,target=/ServiceBus_Emulator/ConfigFiles/Config.json,readonly" \
    --env ACCEPT_EULA=Y \
    --env SQL_SERVER=sql \
    --env MSSQL_SA_PASSWORD \
    mcr.microsoft.com/azure-messaging/servicebus-emulator@sha256:5a96d893b245031740f7d46e0fe5ff282d24b78c4b7d761dd57590f3f010a9b3)

  amqp_address=$(docker port "$emulator_id" 5672/tcp)
  if [[ ! "$amqp_address" =~ ^127\.0\.0\.1:([0-9]+)$ ]]; then
    echo "Service Bus emulator was not published exclusively on IPv4 loopback: $amqp_address" >&2
    exit 1
  fi
  amqp_port="${BASH_REMATCH[1]}"
  health_address=$(docker port "$emulator_id" 5300/tcp)
  if [[ ! "$health_address" =~ ^127\.0\.0\.1:([0-9]+)$ ]]; then
    echo "Service Bus emulator health endpoint was not published exclusively on IPv4 loopback: $health_address" >&2
    exit 1
  fi
  health_port="${BASH_REMATCH[1]}"

  ready=false
  for ((attempt = 1; attempt <= 90; attempt++)); do
    if curl --fail --silent --max-time 2 "http://127.0.0.1:$health_port/health" >/dev/null; then
      ready=true
      break
    fi
    if [[ "$(docker inspect --format '{{.State.Running}}' "$emulator_id")" != "true" ]]; then
      break
    fi
    sleep 2
  done
  if [[ "$ready" != "true" ]]; then
    echo "Disposable Service Bus emulator did not become ready." >&2
    docker logs "$emulator_id" >&2
    exit 1
  fi

  # Microsoft's documented emulator placeholder is not an Azure credential.
  export MORTGAGE_TEST_SERVICEBUS_CONNECTION="Endpoint=sb://127.0.0.1:$amqp_port;SharedAccessKeyName=RootManageSharedAccessKey;SharedAccessKey=SAS_KEY_VALUE;UseDevelopmentEmulator=true"
  dotnet test --project PD.Mortgages.Tests/PD.Mortgages.Tests.csproj \
    --configuration Release --no-build --no-restore \
    --filter-trait "Category=ServiceBusEmulator" --fail-skips on --zero-tests-policy strict
fi
