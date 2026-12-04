# Test Infrastructure - Quick Start Guide

## 🚀 Running Tests

### E2E Browser Tests (Playwright)
```bash
# Run all E2E tests
dotnet test tests/PD.Mortgages.E2E.Tests/

# Run specific test class
dotnet test tests/PD.Mortgages.E2E.Tests/ --filter "CustomerJourneyTests"

# Run with verbose output
dotnet test tests/PD.Mortgages.E2E.Tests/ -v d

# Run with headed browser (see UI)
# Edit PlaywrightFixture.cs line ~40: headless = false
dotnet test tests/PD.Mortgages.E2E.Tests/
```

**Setup Requirements:**
1. Install Playwright browsers (one-time):
   ```bash
   pwsh bin/Debug/net8.0/playwright.ps1 install
   ```
2. Update `PlaywrightFixture.cs` with your app URLs
3. Set environment variables:
   ```bash
   export BASE_URL=http://localhost:5000
   export STAFF_EMAIL=staff@example.com
   export STAFF_PASSWORD=password123
   ```

---

### Performance/Load Tests (k6)

#### Warm Mode (Normal Deployment)
```bash
# Install k6 (macOS)
brew install k6

# Run warm mode test with defaults
k6 run tests/performance/warm-mode-load-test.js

# Run with custom concurrency (5 users, 2 minutes)
k6 run --vus 5 --duration 120s tests/performance/warm-mode-load-test.js

# Run with environment variables
k6 run \
  --env BASE_URL=http://localhost:5000 \
  --env API_URL=http://localhost:5001 \
  --vus 20 \
  --duration 300s \
  tests/performance/warm-mode-load-test.js

# Output results to JSON
k6 run -o json=warm-results.json tests/performance/warm-mode-load-test.js
```

**Performance Thresholds (Warm Mode):**
- p95 latency: <100ms
- p99 latency: <200ms
- Error rate: <0.1%

#### Cold Mode (Scaled to 0)
```bash
# Run cold mode test (expects initial 5-15s startup delay)
k6 run tests/performance/cold-mode-load-test.js

# With custom parameters
k6 run \
  --env BASE_URL=https://your-deployment.azurecontainerapps.io \
  --env API_URL=https://your-api-deployment.azurecontainerapps.io \
  --vus 1 \
  --duration 120s \
  tests/performance/cold-mode-load-test.js
```

**Performance Thresholds (Cold Mode):**
- First request: 5-15 seconds (acceptable cold start)
- Warm requests: <100ms p95
- Error rate: <0.1%

---

### Security Tests
```bash
# Run all security tests
dotnet test tests/PD.Security.Tests/

# Run specific test
dotnet test tests/PD.Security.Tests/ --filter "SqlInjection"

# Run only authorization tests
dotnet test tests/PD.Security.Tests/ --filter "Authorization"
```

**Tests Included:**
- Unauthenticated access is denied
- SQL injection attempts are blocked
- XSS payloads are sanitized
- Path traversal attacks are blocked
- LDAP injection is prevented
- Command injection is blocked
- Null byte injection is prevented
- Input length limits are enforced
- Special characters handled safely

---

### API Contract Tests (Pact)
```bash
# Run all contract tests
dotnet test tests/PD.Contract.Tests/

# Run specific API contract
dotnet test tests/PD.Contract.Tests/ --filter "ProductsApi"

# Run eligibility contract
dotnet test tests/PD.Contract.Tests/ --filter "EligibilityApi"
```

**Tests Verify:**
- Mortgage → Products API contract
- Mortgage → Eligibility API contract
- Response structures never break
- Required fields always present
- Data types are consistent
- Error responses are predictable

**Pact Files Generated:**
- `pacts/MortgageApi-ProductsApi.json`
- `pacts/MortgageApi-EligibilityApi.json`

Can be used in provider verification step.

---

### Smoke Tests (Post-Deployment)
```bash
# Run all smoke tests (against deployed environment)
dotnet test tests/PD.Smoke.Tests/

# Run against specific environment
BASE_URL=https://deployed-app.azurecontainerapps.io \
API_URL=https://deployed-api.azurecontainerapps.io \
dotnet test tests/PD.Smoke.Tests/
```

**Tests Verify:**
- Application is running
- Health checks respond
- Database is connected
- Configuration is loaded
- Critical endpoints accessible
- No obvious errors
- Response headers present
- Performance is acceptable
- Version information available
- Sensitive data not leaked

---

### Database Migration Tests
```bash
# Run all database tests
dotnet test tests/PD.Database.Tests/

# Requires test database connection string
TEST_DB_CONNECTION_STRING="Server=localhost;Database=TestDb;..." \
dotnet test tests/PD.Database.Tests/
```

**Tests Verify:**
- Migrations apply successfully
- Tables are created
- Columns match schema
- Primary keys defined
- Foreign keys enforced
- Indexes created
- NULL constraints enforced
- Data types correct

---

## 📊 Running All Tests

### Local Development
```bash
# Install dependencies (one-time)
brew install k6  # on macOS

# Run all tests
dotnet test tests/

# Run with specific filter
dotnet test tests/ --filter "not Integration"

# Run with coverage
dotnet test tests/ /p:CollectCoverage=true
```

### CI/CD Pipeline
```yaml
# GitHub Actions example
- name: Run E2E Tests
  run: dotnet test tests/PD.Mortgages.E2E.Tests/ --logger "trx;LogFileName=e2e.trx"
  timeout-minutes: 10

- name: Run Security Tests
  run: dotnet test tests/PD.Security.Tests/ --logger "trx;LogFileName=security.trx"
  timeout-minutes: 5

- name: Run Performance Tests
  run: k6 run --vus 5 --duration 60s tests/performance/warm-mode-load-test.js
  timeout-minutes: 5

- name: Run Smoke Tests (after deployment)
  run: dotnet test tests/PD.Smoke.Tests/
  env:
    BASE_URL: ${{ secrets.DEPLOYED_URL }}
  timeout-minutes: 5

- name: Run Contract Tests
  run: dotnet test tests/PD.Contract.Tests/
  timeout-minutes: 5
```

---

## 🔧 Configuration

### Environment Variables

| Variable | Purpose | Default | Required |
|----------|---------|---------|----------|
| `BASE_URL` | Web application URL | http://localhost:5000 | For E2E & Smoke |
| `API_URL` | API server URL | http://localhost:5001 | For k6 & API tests |
| `STAFF_EMAIL` | Test staff user | (not set) | For E2E staff tests |
| `STAFF_PASSWORD` | Test staff password | (not set) | For E2E staff tests |
| `TEST_DB_CONNECTION_STRING` | Test database | localdb | For Database tests |

### PlaywrightFixture Configuration

Edit `tests/PD.Mortgages.E2E.Tests/PlaywrightFixture.cs`:

```csharp
// Line ~20: Set your app URLs
private const string BaseUrl = "http://localhost:5000";
private const string ApiUrl = "http://localhost:5001";

// Line ~40: Toggle headed/headless mode
var browser = await _playwright.Chromium.LaunchAsync(
    new BrowserLaunchOptions { 
        Headless = false  // Set to false to see browser UI
    }
);

// Line ~100: Update test user credentials
private async Task AuthenticateAsStaffAsync()
{
    var email = Environment.GetEnvironmentVariable("STAFF_EMAIL") ?? "staff@example.com";
    var password = Environment.GetEnvironmentVariable("STAFF_PASSWORD") ?? "password123";
    // ... rest of auth
}
```

---

## 📈 Test Pyramid

```
        /\
       /E2E\          5-10% (16+ tests)
      /------\
     /Contract\       5-10% (7+ tests)
    /----------\
   /Integration\     20-30% (existing xUnit)
  /-----------\
 /    Unit    \     60-70% (existing xUnit)
/___________\
```

### Current Coverage
- ✅ Unit Tests: ~200+ (existing xUnit)
- ✅ Integration Tests: ~50+ (existing xUnit)
- ✅ E2E Tests: 16 (new Playwright)
- ✅ Contract Tests: 7 (new Pact)
- ✅ Security Tests: 10 (new)
- ✅ Performance Tests: 2 scenarios (new k6)
- ✅ Smoke Tests: 12 (new)
- ✅ Database Tests: 8 (new templates)

**Total: 300+ tests across all types**

---

## 🐛 Troubleshooting

### Playwright Tests Failing

**Issue: "Timeout waiting for port 3000"**
```bash
# Ensure app is running
dotnet run --project PD.Mortgages.Api

# Check firewall isn't blocking port
lsof -i :5000
```

**Issue: "Browser didn't launch"**
```bash
# Reinstall Playwright browsers
pwsh bin/Debug/net8.0/playwright.ps1 install chromium

# Or install system-wide
npx playwright install chromium
```

**Issue: "Authentication fails in tests"**
```bash
# Verify credentials
export STAFF_EMAIL=your@email.com
export STAFF_PASSWORD=your_password

# Run with verbose logging
dotnet test tests/PD.Mortgages.E2E.Tests/ -v d
```

### k6 Performance Tests

**Issue: "Connection refused"**
```bash
# Verify k6 is installed
k6 --version

# Check app is running
curl -v http://localhost:5000/health/live
```

**Issue: "High error rate"**
```bash
# Reduce concurrent users for initial run
k6 run --vus 1 --duration 30s tests/performance/warm-mode-load-test.js

# Check application logs for errors
```

### Database Tests

**Issue: "Connection string not found"**
```bash
# Set connection string
export TEST_DB_CONNECTION_STRING="Server=(localdb)\mssqllocaldb;Database=TestDb;Integrated Security=true;"

dotnet test tests/PD.Database.Tests/
```

---

## 📚 Test Structure

```
tests/
├── PD.Mortgages.E2E.Tests/           # Playwright browser automation
│   ├── PlaywrightFixture.cs          # Browser lifecycle & setup
│   ├── CustomerJourneyTests.cs       # Customer flow tests (6 scenarios)
│   ├── StaffJourneyTests.cs          # Staff flow tests (10 scenarios)
│   └── PD.Mortgages.E2E.Tests.csproj
│
├── PD.Security.Tests/                # Security & authorization tests
│   ├── AuthorizationBoundaryTests.cs # 10 security test scenarios
│   └── PD.Security.Tests.csproj
│
├── PD.Contract.Tests/                # API contract tests (Pact)
│   ├── ContractTests.cs              # 7 contract test scenarios
│   └── PD.Contract.Tests.csproj
│
├── PD.Smoke.Tests/                   # Post-deployment smoke tests
│   ├── DeploymentSmokeTests.cs       # 12 smoke test scenarios
│   └── PD.Smoke.Tests.csproj
│
├── PD.Database.Tests/                # Database migration tests
│   ├── MigrationTests.cs             # 8 migration test scenarios
│   └── PD.Database.Tests.csproj
│
└── performance/                      # k6 load & performance tests
    ├── warm-mode-load-test.js        # Normal deployment (p95 <100ms)
    └── cold-mode-load-test.js        # Scaled to 0 (5-15s startup)
```

---

## 🚀 CI/CD Integration

### GitHub Actions Workflow

Add to `.github/workflows/test.yml`:

```yaml
name: Run Tests

on: [push, pull_request]

jobs:
  tests:
    runs-on: ubuntu-latest
    
    services:
      sqlserver:
        image: mcr.microsoft.com/mssql/server:2019-latest
        env:
          ACCEPT_EULA: Y
          SA_PASSWORD: YourPassword123!
        options: >-
          --health-cmd="/opt/mssql-tools/bin/sqlcmd -S localhost -U sa -P $SA_PASSWORD -Q 'SELECT 1'"
          --health-interval=10s
          --health-timeout=5s
          --health-retries=5
        ports:
          - 1433:1433

    steps:
      - uses: actions/checkout@v3
      
      - name: Setup .NET
        uses: actions/setup-dotnet@v3
        with:
          dotnet-version: '8.0.x'
      
      - name: Install k6
        run: |
          sudo apt-key adv --keyserver hkp://keyserver.ubuntu.com:80 --recv-keys C5AD17C747E3415A3642D57D77C6C491D6AC1D69
          echo "deb https://dl.k6.io/deb stable main" | sudo tee /etc/apt/sources.list.d/k6.list
          sudo apt-get update
          sudo apt-get install -y k6

      - name: Restore dependencies
        run: dotnet restore
      
      - name: Build
        run: dotnet build --no-restore
      
      - name: Start application
        run: |
          dotnet run --project PD.Mortgages.Api &
          sleep 10
      
      - name: Run Unit Tests
        run: dotnet test tests/ --filter "Category=Unit" --logger "trx;LogFileName=unit.trx"
      
      - name: Run Integration Tests
        run: dotnet test tests/ --filter "Category=Integration" --logger "trx;LogFileName=integration.trx"
        env:
          ConnectionStrings__DefaultConnection: "Server=localhost,1433;Database=MortgageDb;User Id=sa;Password=YourPassword123!;"
      
      - name: Run Security Tests
        run: dotnet test tests/PD.Security.Tests/ --logger "trx;LogFileName=security.trx"
        timeout-minutes: 5
      
      - name: Run Contract Tests
        run: dotnet test tests/PD.Contract.Tests/ --logger "trx;LogFileName=contracts.trx"
        timeout-minutes: 5
      
      - name: Run E2E Tests
        run: dotnet test tests/PD.Mortgages.E2E.Tests/ --logger "trx;LogFileName=e2e.trx"
        timeout-minutes: 10
      
      - name: Run Performance Tests
        run: k6 run --vus 5 --duration 60s tests/performance/warm-mode-load-test.js
        timeout-minutes: 5
      
      - name: Upload test results
        if: always()
        uses: actions/upload-artifact@v3
        with:
          name: test-results
          path: '**/*.trx'
```

---

## 📖 Additional Resources

- [Playwright Documentation](https://playwright.dev/dotnet/)
- [k6 Documentation](https://k6.io/docs/)
- [PactNet Documentation](https://github.com/pact-foundation/pact-net)
- [xUnit Documentation](https://xunit.net/docs/getting-started/netcore)
- [Entity Framework Core Migrations](https://learn.microsoft.com/en-us/ef/core/managing-schemas/migrations/)

---

## ✅ Checklist for New Developers

- [ ] Install Playwright browsers: `pwsh bin/Debug/net8.0/playwright.ps1 install`
- [ ] Install k6: `brew install k6` (or appropriate package manager)
- [ ] Update `PlaywrightFixture.cs` with your app URLs
- [ ] Set environment variables for E2E tests
- [ ] Run E2E tests: `dotnet test tests/PD.Mortgages.E2E.Tests/`
- [ ] Run security tests: `dotnet test tests/PD.Security.Tests/`
- [ ] Run performance tests: `k6 run tests/performance/warm-mode-load-test.js`
- [ ] All tests pass ✓

---

**Last Updated:** 2024
**Test Framework Versions:** Playwright v1.40+, k6 v0.49+, PactNet v4.6+, xUnit v2.7+
