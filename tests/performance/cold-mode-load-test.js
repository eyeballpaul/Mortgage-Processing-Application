/*
 * K6 Cold Mode Load Test
 * 
 * This test measures performance when the application is in COLD MODE:
 * - Minimum scaling set to 0 (containers shut down when idle)
 * - Initial requests trigger container startup (5-15 second cold start)
 * - Subsequent requests run on warm containers
 * 
 * Performance expectations in COLD mode:
 * - Initial request: 5-15 seconds (Azure Container Apps startup delay)
 * - Warm requests: <100ms p95 response time
 * - Error rate: <0.1%
 * 
 * This test is useful for:
 * 1. Validating cold start behavior and acceptable thresholds
 * 2. Detecting regressions in application startup time
 * 3. Planning scaling policies and timeout values
 * 4. Comparing warm vs cold performance characteristics
 * 
 * Run with: k6 run cold-mode-load-test.js
 */

import http from 'k6/http';
import { check, group, sleep } from 'k6';
import { Rate, Trend, Counter, Gauge } from 'k6/metrics';

// Configuration from environment or defaults
const BASE_URL = __ENV.BASE_URL || 'http://localhost:5000';
const API_URL = __ENV.API_URL || 'http://localhost:5001';
const RAMP_UP_DURATION = '30s';
const SUSTAIN_DURATION = '120s';
const COOL_DOWN_DURATION = '30s';
const INITIAL_VUS = 1;        // Start with single user to trigger cold start
const MAX_VUS = 15;           // Scale to 15 concurrent users
const ITERATIONS = 5;         // Each VU performs 5 iterations

// Define custom metrics
const coldStartLatency = new Trend('cold_start_latency', true);
const warmLatency = new Trend('warm_latency', true);
const errorRate = new Rate('error_rate');
const totalRequests = new Counter('total_requests');
const failedRequests = new Counter('failed_requests');
const coldStartRequests = new Counter('cold_start_requests');
const warmRequests = new Counter('warm_requests');

// Test configuration
export const options = {
  stages: [
    // Phase 1: Ramp up - gradually increase load to trigger cold start
    // This allows Azure Container Apps time to scale up containers
    { duration: RAMP_UP_DURATION, target: MAX_VUS },
    
    // Phase 2: Sustain - maintain load to gather warm-state metrics
    // After ramp-up, containers should be warm and ready
    { duration: SUSTAIN_DURATION, target: MAX_VUS },
    
    // Phase 3: Cool down - gracefully reduce load
    // Containers may shut down if idle for too long
    { duration: COOL_DOWN_DURATION, target: 0 },
  ],
  
  thresholds: {
    'cold_start_latency': ['p(95)<15000'],  // Cold start should be <15 seconds (p95)
    'warm_latency': ['p(95)<100', 'p(99)<200'],  // Warm requests should be fast
    'error_rate': ['<0.001'],  // Less than 0.1% errors
    'failed_requests': ['<10'],  // Allow some failures, but not many
  },
  
  // Test execution settings
  noVUSConnectionReuse: false,
  noConnectionReuse: false,
  vus: INITIAL_VUS,
  iterations: ITERATIONS,
};

// Helper function to track if a request is cold or warm
let isColdStart = __VU === 1 && __ITER === 0;

export default function() {
  group('Cold Mode Scenario', () => {
    // Test 1: Health check endpoint (lightweight)
    group('Health Check', () => {
      const start = new Date();
      const response = http.get(`${BASE_URL}/health/live`, {
        tags: { name: 'health_check', scenario: 'cold_mode' },
        timeout: '30s', // Allow 30 seconds for cold start
      });
      const duration = new Date() - start;

      if (isColdStart) {
        coldStartLatency.add(duration);
        coldStartRequests.add(1);
      } else {
        warmLatency.add(duration);
        warmRequests.add(1);
      }

      totalRequests.add(1);
      const success = check(response, {
        'health check is 200': (r) => r.status === 200,
        'health check completes within 30s': () => duration < 30000,
      });

      if (!success) {
        errorRate.add(1);
        failedRequests.add(1);
      }
    });

    // Brief pause between requests
    sleep(1);

    // Test 2: Portal page load
    group('Portal Load', () => {
      const start = new Date();
      const response = http.get(`${BASE_URL}/`, {
        tags: { name: 'portal_load', scenario: 'cold_mode' },
        timeout: '30s',
      });
      const duration = new Date() - start;

      if (isColdStart && duration > 5000) {
        coldStartLatency.add(duration);
        coldStartRequests.add(1);
      } else if (!isColdStart) {
        warmLatency.add(duration);
        warmRequests.add(1);
      }

      totalRequests.add(1);
      const success = check(response, {
        'portal load is 200 or redirect': (r) => r.status === 200 || r.status === 302,
        'portal load completes within 30s': () => duration < 30000,
      });

      if (!success) {
        errorRate.add(1);
        failedRequests.add(1);
      }
    });

    sleep(1);

    // Test 3: API list endpoint
    group('API List Endpoint', () => {
      const start = new Date();
      const response = http.get(`${API_URL}/api/v1/mortgages`, {
        tags: { name: 'api_list', scenario: 'cold_mode' },
        timeout: '30s',
      });
      const duration = new Date() - start;

      if (!isColdStart) {
        warmLatency.add(duration);
        warmRequests.add(1);
      }

      totalRequests.add(1);
      const success = check(response, {
        'api list returns success': (r) => r.status < 400,
        'api list completes within 30s': () => duration < 30000,
      });

      if (!success) {
        errorRate.add(1);
        failedRequests.add(1);
      }
    });

    sleep(1);

    // Test 4: Eligibility check endpoint
    group('Eligibility Check', () => {
      const start = new Date();
      const response = http.post(`${API_URL}/api/v1/eligibility/check`, 
        JSON.stringify({
          loanAmount: 300000,
          propertyValue: 350000,
          loanTerm: 25,
          incomeType: 'employed',
          monthlyIncome: 5000,
        }),
        {
          headers: { 'Content-Type': 'application/json' },
          tags: { name: 'eligibility_check', scenario: 'cold_mode' },
          timeout: '30s',
        }
      );
      const duration = new Date() - start;

      if (!isColdStart) {
        warmLatency.add(duration);
        warmRequests.add(1);
      }

      totalRequests.add(1);
      const success = check(response, {
        'eligibility check succeeds': (r) => r.status < 400,
        'eligibility check completes within 30s': () => duration < 30000,
      });

      if (!success) {
        errorRate.add(1);
        failedRequests.add(1);
      }
    });

    // Mark that cold start phase is complete after first VU's first iteration
    if (isColdStart) {
      isColdStart = false;
    }

    sleep(1);
  });
}

export function teardown() {
  console.log('='.repeat(60));
  console.log('COLD MODE PERFORMANCE TEST SUMMARY');
  console.log('='.repeat(60));
  console.log(`Total Requests: ${totalRequests.value}`);
  console.log(`Failed Requests: ${failedRequests.value}`);
  console.log(`Error Rate: ${(errorRate.value * 100).toFixed(2)}%`);
  console.log('');
  console.log(`Cold Start Requests: ${coldStartRequests.value}`);
  console.log('  - Expected: 5-15 seconds for initial container startup');
  console.log('');
  console.log(`Warm Requests: ${warmRequests.value}`);
  console.log('  - Expected: <100ms p95, <200ms p99');
  console.log('');
  console.log('Note: First request may exceed thresholds due to cold start.');
  console.log('This is expected and acceptable behavior.');
  console.log('='.repeat(60));
}
