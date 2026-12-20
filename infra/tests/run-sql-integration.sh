#!/usr/bin/env bash
set -euo pipefail

export MSSQL_SA_PASSWORD="SqlTest!$(openssl rand -hex 24)"
if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
  echo "::add-mask::$MSSQL_SA_PASSWORD"
fi

container_id=$(docker run --detach --rm \
  --publish 127.0.0.1::1433 \
  --env ACCEPT_EULA=Y \
  --env MSSQL_SA_PASSWORD \
  mcr.microsoft.com/mssql/server@sha256:aa8b3d8c1fcfbc2613c30c9f47df4cdb83cca7d1af3793809be23d9268dc8aff)

cleanup() {
  if docker inspect "$container_id" >/dev/null 2>&1; then
    docker stop "$container_id" >/dev/null
  fi
}
trap cleanup EXIT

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
