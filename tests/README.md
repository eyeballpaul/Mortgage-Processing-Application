# Testing

From the repository root, install the SDK selected by
[`global.json`](../global.json), then run the same solution build and test
commands used by [CI](../.github/workflows/ci.yml):

```bash
dotnet restore PD.Mortgages.slnx
dotnet build PD.Mortgages.slnx --configuration Release --no-restore
dotnet test --solution PD.Mortgages.slnx --configuration Release --no-build --no-restore
```

The solution uses Microsoft.Testing.Platform through `global.json`. Inspect
the actual test output for passed, failed and skipped counts; do not interpret
skipped tests as passed. Some integration tests require external services.
See the [local development guide](../README.md#local-development-with-aspire)
for SQL and Service Bus emulator prerequisites and cleanup warnings.

CI additionally runs the deployment-script tests listed in its workflow, a
transitive NuGet vulnerability check, simulated browser tests and the
disposable SQL and Service Bus emulator tests described below. Mocked
deployment tests are not live Azure validation.

## Browser and integration tests

The separate [`PD.Mortgages.E2E.Tests`](PD.Mortgages.E2E.Tests/) project is not
in the solution. CI runs an isolated headless customer-to-staff journey with
simulated identities and in-memory storage, and SQL-backed browser journeys
including submission recovery and staff correction. These do not exercise live
Entra authentication or Azure services. See the
[simulated browser journey](../README.md#automated-customer-to-staff-browser-journey)
or the separate [interactive journey](../README.md#interactive-local-customer-to-staff-browser-journey),
which requires a graphical desktop and test accounts and retains local data.

SQL and Service Bus tests are skipped in the normal solution run without
their connection settings. The documented
[disposable integration script](../README.md#disposable-sql-and-service-bus-integration-tests)
starts isolated containers, runs those tests and the SQL browser journeys, and
removes the containers. Running it with `--with-servicebus --with-browser`
accepts the SQL Server and Service Bus emulator licenses linked in the README.
Do not target shared or live databases.

The standalone contract, database, security and deployment-smoke projects are
also outside the solution and are not run by the main CI workflow. They compile,
but should not be counted as verified application coverage:

- The Pact tests exercise sample interactions against a mock, not the actual
  consumers or providers. Pact files are written under the test output's `pacts`
  directory and merged across runs; remove stale files before relying on them.
- The database project has placeholder context setup and schema expectations.
  Do not point it at a shared or live database.
- The security project's validation tests link shared source directly; this
  does not establish that the API uses that source. Its HTTP tests and the
  deployment-smoke tests still need validation against current routes and
  safely configured targets.

These standalone projects use xUnit v2 and VSTest. For example, to run the
mock Pact tests after building the project:

```bash
dotnet build tests/PD.Contract.Tests/PD.Contract.Tests.csproj --configuration Release
dotnet vstest tests/PD.Contract.Tests/bin/Release/net11.0/PD.Contract.Tests.dll
```

Existing solution tests do cover selected authorization, API, domain and SQL
migration behavior. The disposable SQL migration fixture includes a legacy
application snapshot and a customer-owned corrected submission with documents,
audit and outbox data; it checks that these remain usable after the staff
display-name migration.

## Load tests

The [k6 warm-mode script](performance/warm-mode-load-test.js) is illustrative
and must be updated for current routes, authentication and measured
objectives before use. Its `error_rate` threshold of `0.1` means 10%, despite
the comment describing 0.1%. Its thresholds are not agreed service objectives.
There is no validated cold-start benchmark in this repository.

Before running browser, load, SQL or queue tests, verify the target is an
isolated test environment with fictional data and understand any data,
resource and cost effects. Live Azure scaling, recovery and email delivery
require separate controlled validation.
