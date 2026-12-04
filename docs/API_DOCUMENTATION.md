# API Documentation & Configuration Guide

**Last Updated**: 2024-12-04  
**Document Version**: 1.0  
**Status**: Active  
**Audience**: API Consumers, Integration Partners, Developers  

---

## Table of Contents

1. [API Overview](#api-overview)
2. [Environment Configuration](#environment-configuration)
3. [API Endpoints](#api-endpoints)
4. [Authentication & Authorization](#authentication--authorization)
5. [Rate Limiting](#rate-limiting)
6. [Error Handling](#error-handling)
7. [Configuration Variables](#configuration-variables)
8. [Integration Examples](#integration-examples)

---

## API Overview

### Available APIs

| API | Purpose | Base URL | Status |
|-----|---------|----------|--------|
| **Mortgages API** | Loan applications, underwriting, processing | `https://api.example.com/mortgages` | ✅ Production |
| **Products API** | Loan products, terms, rates | `https://api.example.com/products` | ✅ Production |
| **Eligibility API** | Customer eligibility determination | `https://api.example.com/eligibility` | ✅ Production |

### API Architecture

```
Client Applications
│
├─ Web Portal (Customer)
├─ Web Portal (Staff)
└─ Mobile App (Future)
     │
     └─ API Gateway
        ├─ Authentication/Authorization
        ├─ Rate Limiting
        └─ Request Routing
             │
             ├─ Mortgages API (Loans)
             ├─ Products API (Products)
             ├─ Eligibility API (Eligibility)
             └─ Notifications Worker (Background)
```

### API Response Format

All APIs use **RFC 7807 Problem Details** format for consistency:

**Success Response**:
```json
{
  "status": 200,
  "data": {
    "id": "loan-123",
    "type": "FHA",
    "status": "approved"
  },
  "timestamp": "2024-12-04T17:30:00Z",
  "traceId": "0HN1GG7DFES7Q:00000001"
}
```

**Error Response**:
```json
{
  "type": "https://api.example.com/problems/validation-error",
  "title": "Validation Failed",
  "status": 400,
  "detail": "One or more validation errors occurred",
  "instance": "/api/mortgages",
  "traceId": "0HN1GG7DFES7Q:00000001",
  "errors": {
    "loanAmount": ["Must be between 50000 and 5000000"],
    "interestRate": ["Must be between 2.5 and 8.5"]
  }
}
```

---

## Environment Configuration

### Development Environment

```bash
API_BASE_URL=http://localhost:5000
DATABASE_URL=Server=localhost;Database=MortgageDb_Dev;...
AUTHENTICATION_ISSUER=http://localhost:5000
AUTHENTICATION_AUDIENCE=http://localhost:5000
LOG_LEVEL=Debug
```

### Staging Environment

```bash
API_BASE_URL=https://staging-api.example.com
DATABASE_URL=Server=mortgage-staging-sql.database.windows.net;...
AUTHENTICATION_ISSUER=https://staging-auth.example.com
AUTHENTICATION_AUDIENCE=https://staging-api.example.com
LOG_LEVEL=Information
```

### Production Environment

```bash
API_BASE_URL=https://api.example.com
DATABASE_URL=Server=mortgage-prod-sql.database.windows.net;...
AUTHENTICATION_ISSUER=https://auth.example.com
AUTHENTICATION_AUDIENCE=https://api.example.com
LOG_LEVEL=Information
```

---

## API Endpoints

### Mortgages API

**Base URL**: `/api/mortgages`

#### Create Mortgage Application

```http
POST /api/mortgages

Content-Type: application/json
Authorization: Bearer <token>

{
  "customerId": "cust-123",
  "propertyAddress": {
    "street": "123 Main St",
    "city": "Springfield",
    "state": "IL",
    "zipCode": "62701"
  },
  "loanAmount": 300000,
  "loanTerm": 30,
  "downPayment": 60000,
  "propertyValue": 360000,
  "employmentStatus": "employed",
  "annualIncome": 150000
}
```

**Response** (201 Created):
```json
{
  "id": "mtg-abc123",
  "status": "submitted",
  "createdAt": "2024-12-04T17:30:00Z",
  "links": {
    "self": "/api/mortgages/mtg-abc123",
    "status": "/api/mortgages/mtg-abc123/status"
  }
}
```

#### Get Mortgage Details

```http
GET /api/mortgages/{id}

Authorization: Bearer <token>
```

**Response** (200 OK):
```json
{
  "id": "mtg-abc123",
  "status": "under-review",
  "customerId": "cust-123",
  "loanAmount": 300000,
  "loanTerm": 30,
  "downPayment": 60000,
  "underwritingStatus": "pending-appraisal",
  "lastUpdated": "2024-12-04T17:35:00Z"
}
```

#### Update Mortgage Application

```http
PUT /api/mortgages/{id}

Authorization: Bearer <token>
Content-Type: application/json

{
  "customerId": "cust-123",
  "loanAmount": 310000
}
```

**Response** (200 OK):
```json
{
  "id": "mtg-abc123",
  "status": "updated",
  "lastUpdated": "2024-12-04T17:40:00Z"
}
```

#### List Mortgages

```http
GET /api/mortgages?pageNumber=1&pageSize=20&status=submitted

Authorization: Bearer <token>
```

**Response** (200 OK):
```json
{
  "data": [
    {
      "id": "mtg-abc123",
      "status": "submitted",
      "customerId": "cust-123",
      "loanAmount": 300000
    }
  ],
  "pagination": {
    "pageNumber": 1,
    "pageSize": 20,
    "totalItems": 150,
    "totalPages": 8
  }
}
```

### Products API

**Base URL**: `/api/products`

#### Get Available Products

```http
GET /api/products

Authorization: Bearer <token>
```

**Response** (200 OK):
```json
{
  "data": [
    {
      "id": "prod-fha",
      "name": "FHA Loan",
      "minLoanAmount": 50000,
      "maxLoanAmount": 1000000,
      "terms": [15, 20, 30],
      "rates": {
        "15Year": 5.25,
        "20Year": 5.50,
        "30Year": 5.75
      }
    },
    {
      "id": "prod-conventional",
      "name": "Conventional Loan",
      "minLoanAmount": 100000,
      "maxLoanAmount": 5000000,
      "terms": [15, 20, 30],
      "rates": {
        "15Year": 4.75,
        "20Year": 5.00,
        "30Year": 5.25
      }
    }
  ]
}
```

### Eligibility API

**Base URL**: `/api/eligibility`

#### Check Customer Eligibility

```http
POST /api/eligibility/check

Authorization: Bearer <token>
Content-Type: application/json

{
  "customerId": "cust-123",
  "loanAmount": 300000,
  "propertyValue": 360000,
  "annualIncome": 150000,
  "creditScore": 720
}
```

**Response** (200 OK):
```json
{
  "customerId": "cust-123",
  "isEligible": true,
  "maxLoanAmount": 450000,
  "recommendations": [
    "Pre-approval available",
    "Recommended loan term: 30 years"
  ],
  "details": {
    "debtToIncomeRatio": 0.32,
    "maxAllowedRatio": 0.43,
    "loanToValueRatio": 0.83
  }
}
```

---

## Authentication & Authorization

### Bearer Token Authentication

All requests require a valid JWT Bearer token:

```http
Authorization: Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...
```

### Getting a Token

```bash
# Request token
curl -X POST https://auth.example.com/token \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "grant_type=client_credentials" \
  -d "client_id=your-client-id" \
  -d "client_secret=your-client-secret" \
  -d "scope=api"

# Response
{
  "access_token": "eyJhbGciOiJIUzI1NiIs...",
  "token_type": "Bearer",
  "expires_in": 3600
}
```

### Token Validation

Tokens include:
- **iss** (issuer): https://auth.example.com
- **aud** (audience): https://api.example.com
- **exp** (expiration): Unix timestamp
- **sub** (subject): User ID
- **roles**: ["customer", "staff", "admin"]

### Role-Based Access

| Endpoint | Role | Permission |
|----------|------|-----------|
| POST /mortgages | customer, staff | Create applications |
| GET /mortgages/{id} | customer (own), staff | View details |
| PUT /mortgages/{id} | staff (only) | Modify application |
| DELETE /mortgages/{id} | admin (only) | Delete application |

---

## Rate Limiting

### Rate Limit Headers

All responses include rate limit information:

```http
X-RateLimit-Limit: 100
X-RateLimit-Remaining: 95
X-RateLimit-Reset: 1733353800
Retry-After: 60
```

### Limits by Role

| Role | Limit | Window |
|------|-------|--------|
| Unauthenticated | 10 req/min | Per IP |
| Customer | 100 req/min | Per user |
| Staff | 1000 req/min | Per user |
| Admin | Unlimited | - |

### Handling Rate Limits

```bash
# Example: Rate limit exceeded
HTTP/1.1 429 Too Many Requests

{
  "type": "https://api.example.com/problems/rate-limit-exceeded",
  "title": "Rate Limit Exceeded",
  "status": 429,
  "detail": "You have exceeded the rate limit of 100 requests per minute",
  "retryAfter": 60
}
```

**Best Practices**:
- Implement exponential backoff
- Cache responses when possible
- Batch requests where available
- Request higher limits if needed

---

## Error Handling

### HTTP Status Codes

| Status | Meaning | Example |
|--------|---------|---------|
| 200 | Success | Request succeeded |
| 201 | Created | Resource created |
| 204 | No Content | Successful, no body |
| 400 | Bad Request | Invalid input |
| 401 | Unauthorized | Invalid token |
| 403 | Forbidden | Insufficient permissions |
| 404 | Not Found | Resource not found |
| 409 | Conflict | Duplicate/state conflict |
| 429 | Too Many Requests | Rate limit exceeded |
| 500 | Server Error | Internal error |
| 503 | Unavailable | Service temporarily down |

### Error Response Format

```json
{
  "type": "https://api.example.com/problems/validation-error",
  "title": "Validation Failed",
  "status": 400,
  "detail": "One or more validation errors occurred",
  "instance": "/api/mortgages",
  "traceId": "0HN1GG7DFES7Q:00000001",
  "errors": {
    "loanAmount": [
      "Must be at least 50000",
      "Must be less than 5000000"
    ],
    "downPayment": [
      "Must be at least 10% of property value"
    ]
  }
}
```

### Common Errors

**401 Unauthorized**: Token missing or invalid
```json
{
  "type": "https://api.example.com/problems/unauthorized",
  "title": "Unauthorized",
  "status": 401,
  "detail": "Missing or invalid authorization token"
}
```

**403 Forbidden**: User lacks required role
```json
{
  "type": "https://api.example.com/problems/forbidden",
  "title": "Forbidden",
  "status": 403,
  "detail": "You do not have permission to perform this action"
}
```

**404 Not Found**: Resource doesn't exist
```json
{
  "type": "https://api.example.com/problems/not-found",
  "title": "Not Found",
  "status": 404,
  "detail": "Mortgage application 'mtg-invalid' not found"
}
```

---

## Configuration Variables

### Complete List

| Variable | Type | Required | Example | Notes |
|----------|------|----------|---------|-------|
| `API_BASE_URL` | String | Yes | `https://api.example.com` | Base URL for APIs |
| `DATABASE_CONNECTION_STRING` | String | Yes | `Server=...` | SQL connection |
| `KEY_VAULT_NAME` | String | Yes | `mortgage-prod-kv` | Azure Key Vault |
| `AUTHENTICATION_ISSUER` | String | Yes | `https://auth.example.com` | Token issuer |
| `AUTHENTICATION_AUDIENCE` | String | Yes | `https://api.example.com` | Token audience |
| `LOGGING_LEVEL` | String | No | `Information` | Log level |
| `ALLOW_CORS_ORIGINS` | String | No | `https://portal.example.com` | CORS allowed origins |
| `RATE_LIMIT_ENABLED` | Boolean | No | `true` | Enable rate limiting |
| `RATE_LIMIT_REQUESTS_PER_MINUTE` | Integer | No | `100` | Requests per minute |
| `HEALTH_CHECK_INTERVAL_SECONDS` | Integer | No | `30` | Health check interval |
| `DATABASE_COMMAND_TIMEOUT_SECONDS` | Integer | No | `30` | Query timeout |
| `EXTERNAL_API_TIMEOUT_SECONDS` | Integer | No | `10` | Dependency timeout |

### Configuration Sources (Priority Order)

1. **Environment Variables** (highest priority)
2. **Azure App Configuration**
3. **Azure Key Vault**
4. **appsettings.json** (lowest priority)

**Example** - Database password resolution:
```csharp
// 1. Check environment variable
var password = Environment.GetEnvironmentVariable("DATABASE_PASSWORD");

// 2. If not found, check Key Vault
if (string.IsNullOrEmpty(password)) {
    password = await keyVaultClient.GetSecretAsync("DatabasePassword");
}

// 3. Use default from appsettings (not recommended)
password ??= configuration["Database:Password"];
```

---

## Integration Examples

### cURL Examples

```bash
# 1. Get authentication token
TOKEN=$(curl -s -X POST https://auth.example.com/token \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "grant_type=client_credentials" \
  -d "client_id=$CLIENT_ID" \
  -d "client_secret=$CLIENT_SECRET" | jq -r '.access_token')

# 2. Create mortgage application
curl -X POST https://api.example.com/api/mortgages \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "customerId": "cust-123",
    "loanAmount": 300000,
    "loanTerm": 30,
    "propertyValue": 360000
  }'

# 3. Check eligibility
curl -X POST https://api.example.com/api/eligibility/check \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "customerId": "cust-123",
    "loanAmount": 300000
  }' | jq .

# 4. List products
curl -X GET https://api.example.com/api/products \
  -H "Authorization: Bearer $TOKEN" | jq .
```

### .NET Client Example

```csharp
using var client = new HttpClient();
client.DefaultRequestHeaders.Authorization = 
    new AuthenticationHeaderValue("Bearer", accessToken);

// Create mortgage
var request = new
{
    customerId = "cust-123",
    loanAmount = 300000,
    propertyValue = 360000
};

var json = JsonSerializer.Serialize(request);
var content = new StringContent(json, Encoding.UTF8, "application/json");

var response = await client.PostAsync(
    "https://api.example.com/api/mortgages", 
    content);

var result = await response.Content.ReadAsAsync<MortgageResponse>();
Console.WriteLine($"Created: {result.Id}");
```

### TypeScript/Node.js Example

```typescript
import axios from 'axios';

const client = axios.create({
  baseURL: 'https://api.example.com',
  headers: {
    'Authorization': `Bearer ${accessToken}`,
    'Content-Type': 'application/json'
  }
});

// Create mortgage
const createMortgage = async (data) => {
  try {
    const response = await client.post('/api/mortgages', data);
    return response.data;
  } catch (error) {
    console.error('Error:', error.response?.data);
  }
};

// Check eligibility
const checkEligibility = async (customerId, loanAmount) => {
  try {
    const response = await client.post('/api/eligibility/check', {
      customerId,
      loanAmount
    });
    return response.data;
  } catch (error) {
    console.error('Error:', error.response?.data);
  }
};
```

### Python Example

```python
import requests
import json

# Get token
response = requests.post('https://auth.example.com/token', data={
    'grant_type': 'client_credentials',
    'client_id': CLIENT_ID,
    'client_secret': CLIENT_SECRET,
    'scope': 'api'
})

token = response.json()['access_token']

# Create client
headers = {'Authorization': f'Bearer {token}'}
base_url = 'https://api.example.com'

# Create mortgage
data = {
    'customerId': 'cust-123',
    'loanAmount': 300000,
    'propertyValue': 360000
}

response = requests.post(
    f'{base_url}/api/mortgages',
    headers=headers,
    json=data
)

print(response.json())

# Check eligibility
response = requests.post(
    f'{base_url}/api/eligibility/check',
    headers=headers,
    json={'customerId': 'cust-123', 'loanAmount': 300000}
)

print(response.json())
```

---

## Troubleshooting

### "401 Unauthorized: Invalid token"

**Cause**: Token is missing, expired, or invalid

**Solution**:
1. Verify token is in `Authorization: Bearer <token>` format
2. Check token expiration time
3. Request new token if expired
4. Verify client credentials are correct

### "403 Forbidden"

**Cause**: User lacks required role

**Solution**:
1. Check user's roles in token
2. Verify role required for endpoint
3. Request access from administrator
4. Use correct user/service principal

### "429 Too Many Requests"

**Cause**: Rate limit exceeded

**Solution**:
1. Implement exponential backoff
2. Wait for `Retry-After` seconds before retrying
3. Batch requests if possible
4. Request higher limit for service account

### "500 Internal Server Error"

**Cause**: Server-side error

**Solution**:
1. Check if service is down (health endpoint)
2. Review error details in response `detail` field
3. Check application logs (provide traceId)
4. Retry after 30 seconds
5. Contact support if persistent

---

## Support

For API issues:
- 📧 Email: api-support@example.com
- 📞 Phone: 1-800-MORTGAGE
- 💬 Slack: #api-support (internal team)
- 📚 Documentation: https://docs.example.com/api

---

## See Also

- [CI/CD Pipelines](./CI_CD_PIPELINES.md) - Deployment procedures
- [Health Checks](./HEALTH_CHECKS.md) - Service monitoring
- [Logging & Monitoring](./LOGGING_AND_MONITORING.md) - Log queries
