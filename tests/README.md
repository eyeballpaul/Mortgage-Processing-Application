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

CI additionally runs the deployment-script tests listed in its workflow and a
transitive NuGet vulnerability check. Mocked deployment tests are not live
Azure validation.

## Browser and load test code

The separate [`PD.Mortgages.E2E.Tests`](PD.Mortgages.E2E.Tests/) project is not
in the solution. Its fixture and selectors need to be adapted and validated
against the running customer and staff applications and their authentication.
Do not treat its presence as proof of end-to-end coverage.

The [k6 warm-mode script](performance/warm-mode-load-test.js) is illustrative
and must be updated for current routes, authentication and measured
objectives before use. Its `error_rate` threshold of `0.1` means 10%, despite
the comment describing 0.1%. Its thresholds are not agreed service objectives.
There is no validated cold-start benchmark in this repository.

Before running browser, load, SQL or queue tests, verify the target is an
isolated test environment with fictional data and understand any data,
resource and cost effects. Live Azure scaling, recovery and email delivery
require separate controlled validation.
