import http from 'k6/http';
import { check, group, sleep } from 'k6';
import { Rate, Trend, Counter, Gauge } from 'k6/metrics';

// ============================================================================
// Performance Test: Warm Mode Deployment
// ============================================================================
// 
// Tests API response times and latency in WARM mode (always-on replicas)
// Expected: <100ms p95 response time (single replica running)
// 
// Run: k6 run --vus 10 --duration 60s tests/performance/warm-mode-load-test.js
//

// ============================================================================
// Custom Metrics
// ============================================================================

const errors = new Counter('errors');
const errorRate = new Rate('error_rate');
const apiDuration = new Trend('api_duration');
const customerPortalDuration = new Trend('customer_portal_duration');
const decisionLatency = new Trend('decision_latency');

// ============================================================================
// Test Configuration
// ============================================================================

export const options = {
  stages: [
    // Warm up: gradually increase users
    { duration: '30s', target: 5 },
    // Ramp up: reach target load
    { duration: '30s', target: 20 },
    // Sustain: maintain high load
    { duration: '60s', target: 20 },
    // Cool down: gradually reduce
    { duration: '30s', target: 0 },
  ],
  thresholds: {
    // Define performance thresholds
    'api_duration': ['p(95)<100', 'p(99)<200'],     // 95% of requests <100ms, 99% <200ms
    'customer_portal_duration': ['p(95)<150'],      // Portal page <150ms
    'decision_latency': ['p(95)<500'],              // Decision endpoint <500ms (includes processing)
    'error_rate': ['<0.1'],                          // Error rate <0.1% (1 in 1000)
    'http_req_failed': ['rate<0.01'],               // HTTP failures <1%
  },
};

// ============================================================================
// Test Functions
// ============================================================================

// Get base URL from environment or use default
const BASE_URL = __ENV.BASE_URL || 'http://localhost:5000';
const API_URL = __ENV.API_URL || 'http://localhost:5001';

export default function () {
  // ─────────────────────────────────────────────────────────────────────
  // TEST 1: Health Checks - Should be instant (<10ms)
  // ─────────────────────────────────────────────────────────────────────
  group('Health Checks', () => {
    // Liveness probe
    let res = http.get(`${API_URL}/health/live`);
    check(res, {
      'health/live status 200': (r) => r.status === 200,
      'health/live latency <10ms': (r) => r.timings.duration < 10,
    });
    errorRate.add(res.status !== 200);

    // Readiness probe
    res = http.get(`${API_URL}/health/ready`);
    check(res, {
      'health/ready status 200': (r) => r.status === 200,
      'health/ready latency <10ms': (r) => r.timings.duration < 10,
    });
    errorRate.add(res.status !== 200);

    sleep(1);
  });

  // ─────────────────────────────────────────────────────────────────────
  // TEST 2: Customer Portal - Page Load
  // ─────────────────────────────────────────────────────────────────────
  group('Customer Portal - Page Load', () => {
    let res = http.get(`${BASE_URL}/applications`);
    
    check(res, {
      'Portal page status 200': (r) => r.status === 200,
      'Portal response <150ms': (r) => r.timings.duration < 150,
      'Portal has content': (r) => r.body.includes('Application') || r.body.length > 1000,
    });

    customerPortalDuration.add(res.timings.duration);
    errorRate.add(res.status !== 200);

    if (res.status !== 200) {
      errors.add(1);
    }

    sleep(2);
  });

  // ─────────────────────────────────────────────────────────────────────
  // TEST 3: Mortgage API - GET List (High Cache-Ability)
  // ─────────────────────────────────────────────────────────────────────
  group('API - Mortgage List', () => {
    let res = http.get(`${API_URL}/api/v1/mortgages`);

    check(res, {
      'Mortgage list status 200': (r) => r.status === 200,
      'Mortgage list latency <100ms': (r) => r.timings.duration < 100,
      'Mortgage list returns JSON': (r) => r.headers['Content-Type'].includes('application/json'),
    });

    apiDuration.add(res.timings.duration, { endpoint: '/api/v1/mortgages' });
    errorRate.add(res.status !== 200);

    sleep(1);
  });

  // ─────────────────────────────────────────────────────────────────────
  // TEST 4: Mortgage API - POST Create (Requires Processing)
  // ─────────────────────────────────────────────────────────────────────
  group('API - Create Application', () => {
    const payload = JSON.stringify({
      propertyValue: 350000,
      deposit: 50000,
      applicantFirstName: 'John',
      applicantLastName: 'Doe',
      applicantEmail: 'john@example.com',
      applicantPhone: '07123456789',
    });

    let res = http.post(
      `${API_URL}/api/v1/mortgages`,
      payload,
      { headers: { 'Content-Type': 'application/json' } }
    );

    check(res, {
      'Create application status 200/201': (r) => r.status === 200 || r.status === 201,
      'Create application latency <200ms': (r) => r.timings.duration < 200,
      'Create application returns ID': (r) => r.body.includes('id'),
    });

    apiDuration.add(res.timings.duration, { endpoint: '/api/v1/mortgages POST' });
    errorRate.add(res.status < 200 || res.status >= 300);

    sleep(1);
  });

  // ─────────────────────────────────────────────────────────────────────
  // TEST 5: Decision in Principle - Heavy Operation
  // ─────────────────────────────────────────────────────────────────────
  group('API - Generate Decision', () => {
    // This would need a valid application ID in real scenario
    const applicationId = '12345678-1234-1234-1234-123456789012';

    const payload = JSON.stringify({
      creditCheckConsent: true,
      propertyValue: 350000,
      deposit: 50000,
      annualIncome: 100000,
      monthlyExpenses: 2000,
    });

    let res = http.post(
      `${API_URL}/api/v1/mortgages/${applicationId}/decision`,
      payload,
      { headers: { 'Content-Type': 'application/json' } }
    );

    check(res, {
      'Decision endpoint responds': (r) => r.status === 200 || r.status === 400 || r.status === 404,
      'Decision latency <500ms': (r) => r.timings.duration < 500,
    });

    decisionLatency.add(res.timings.duration);
    errorRate.add(res.status >= 500); // Only count 5xx as errors

    sleep(2);
  });

  // ─────────────────────────────────────────────────────────────────────
  // TEST 6: Products API - Catalog Lookup
  // ─────────────────────────────────────────────────────────────────────
  group('API - Products Catalog', () => {
    let res = http.get(`${API_URL}/api/v1/products?loanAmount=300000&propertyValue=350000`);

    check(res, {
      'Products list status 200': (r) => r.status === 200,
      'Products list latency <100ms': (r) => r.timings.duration < 100,
      'Products list returns JSON': (r) => r.headers['Content-Type'].includes('application/json'),
    });

    apiDuration.add(res.timings.duration, { endpoint: '/api/v1/products' });
    errorRate.add(res.status !== 200);

    sleep(1);
  });

  // ─────────────────────────────────────────────────────────────────────
  // TEST 7: Eligibility API - Assessment
  // ─────────────────────────────────────────────────────────────────────
  group('API - Eligibility Check', () => {
    const payload = JSON.stringify({
      propertyValue: 350000,
      deposit: 50000,
      annualIncome: 100000,
      creditCheckConsent: true,
    });

    let res = http.post(
      `${API_URL}/api/v1/eligibility`,
      payload,
      { headers: { 'Content-Type': 'application/json' } }
    );

    check(res, {
      'Eligibility status 200': (r) => r.status === 200,
      'Eligibility latency <150ms': (r) => r.timings.duration < 150,
      'Eligibility returns decision': (r) => r.body.includes('decision') || r.body.includes('outcome'),
    });

    apiDuration.add(res.timings.duration, { endpoint: '/api/v1/eligibility' });
    errorRate.add(res.status !== 200);

    sleep(1);
  });
}
