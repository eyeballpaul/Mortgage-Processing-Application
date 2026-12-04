# Security Hardening Documentation

This document describes the security measures implemented in the Mortgage Processing Application, including security headers, CORS configuration, rate limiting, and input validation.

## Table of Contents

1. [Security Headers](#security-headers)
2. [CORS Configuration](#cors-configuration)
3. [Rate Limiting](#rate-limiting)
4. [Input Validation & Sanitization](#input-validation--sanitization)
5. [Authentication & Authorization](#authentication--authorization)
6. [Sensitive Data Handling](#sensitive-data-handling)
7. [API Security](#api-security)
8. [Vulnerability Disclosure](#vulnerability-disclosure)
9. [Incident Response](#incident-response)

## Security Headers

All APIs implement comprehensive security headers via the `SecurityHeadersMiddleware` to protect against common web vulnerabilities.

### Implemented Headers

| Header | Value | Purpose |
|--------|-------|---------|
| **Content-Security-Policy** | `default-src 'self'` | Restricts content loading to the same origin, preventing XSS attacks |
| **X-Content-Type-Options** | `nosniff` | Prevents browsers from MIME-type sniffing |
| **X-Frame-Options** | `DENY` | Prevents clickjacking attacks by blocking iframe embedding |
| **X-XSS-Protection** | `1; mode=block` | Legacy XSS protection (modern browsers use CSP) |
| **Strict-Transport-Security** | `max-age=31536000; includeSubDomains` | Enforces HTTPS for 1 year including subdomains |
| **Referrer-Policy** | `strict-origin-when-cross-origin` | Controls referrer information sent in requests |
| **Permissions-Policy** | `geolocation=(), microphone=(), camera=(), payment=()` | Disables access to sensitive device APIs |
| **X-Permitted-Cross-Domain-Policies** | `none` | Prevents cross-domain access via Flash/PDF |
| **Server** | *(removed)* | Removes server identification from responses |

### Configuration

Security headers are automatically applied to all responses by the `SecurityHeadersMiddleware`, which runs at the beginning of the request pipeline:

```csharp
// In Program.cs
app.UseSecurityHeaders();
```

### Customization

To modify security headers for specific environments (e.g., allow more permissive CSP in development), edit the `SecurityHeadersMiddleware.cs` file:

```csharp
var environment = context.RequestServices.GetRequiredService<IWebHostEnvironment>();
if (environment.IsDevelopment())
{
    // Use more permissive settings in development
    context.Response.Headers["Content-Security-Policy"] = "default-src 'self' 'unsafe-inline'";
}
```

## CORS Configuration

CORS is configured per environment to allow only trusted origins, preventing unauthorized cross-origin requests.

### Configuration File

CORS settings are defined in `appsettings.json`:

```json
{
  "CorsSettings": {
    "Enabled": true,
    "AllowedOrigins": ["http://localhost:3000", "http://localhost:5173"],
    "AllowedMethods": ["GET", "POST", "PUT", "DELETE", "OPTIONS", "PATCH"],
    "AllowedHeaders": ["Content-Type", "Authorization", "X-Requested-With", "X-ClientId"],
    "ExposedHeaders": ["X-Total-Count", "X-Page-Count", "Retry-After"],
    "AllowCredentials": false,
    "MaxAge": 3600
  }
}
```

### Per-Environment Configuration

**Development (appsettings.Development.json):**
```json
{
  "CorsSettings": {
    "AllowedOrigins": [
      "http://localhost:3000",
      "http://localhost:5000", 
      "http://localhost:5173",
      "https://localhost:5173"
    ]
  }
}
```

**Staging (appsettings.Staging.json):**
```json
{
  "CorsSettings": {
    "AllowedOrigins": ["https://staging-mortgages.example.com"]
  }
}
```

**Production (appsettings.Production.json):**
```json
{
  "CorsSettings": {
    "AllowedOrigins": ["https://mortgages.example.com"],
    "AllowCredentials": false,
    "MaxAge": 86400
  }
}
```

### Implementation

CORS is registered and used in `Program.cs`:

```csharp
// Register CORS services
builder.Services.AddMortgageApiCors(builder.Configuration);

// Use CORS middleware (after security headers)
app.UseMortgageApiCors(builder.Configuration);
```

### Best Practices

- **Never use `"*"` wildcard in production**: Always specify explicit origins
- **Use HTTPS in production**: Set origins to `https://` only
- **Keep AllowCredentials false unless necessary**: Avoid exposing authentication cookies
- **Regularly review allowed origins**: Remove outdated development domains
- **Monitor CORS errors**: Log and investigate unexpected CORS rejections

## Rate Limiting

The application implements comprehensive rate limiting to protect against abuse and denial-of-service attacks.

### Configuration

Rate limiting is configured in `appsettings.json`:

```json
{
  "RateLimiting": {
    "Enabled": true,
    "GlobalRequestsPerMinute": 100,
    "AuthenticatedMultiplier": 10,
    "QueueLimit": 0,
    "EndpointLimits": {
      "/api/mortgages/applications": 50,
      "/api/mortgages/documents": 20
    }
  }
}
```

### Rate Limiting Strategies

#### Global Rate Limit
- **Unauthenticated users**: 100 requests/minute per IP address
- **Authenticated users**: 1000 requests/minute per IP address (10x multiplier)
- **Health check endpoints**: No rate limiting (`/health/*`)

#### Per-Endpoint Rate Limits
Specific endpoints can have custom limits:

| Endpoint | Limit | Reason |
|----------|-------|--------|
| `/api/mortgages/applications` | 50/min | Creation-intensive |
| `/api/mortgages/documents` | 20/min | File upload overhead |
| `/api/products` | 50/min | Product catalog queries |
| `/api/eligibility` | 100/min | Eligibility checks |

### Response Headers

When rate limit is exceeded, the API responds with **HTTP 429 (Too Many Requests)**:

```http
HTTP/1.1 429 Too Many Requests
Retry-After: 60
Content-Type: application/json

{
  "message": "Rate limit exceeded. Please try again later.",
  "retryAfter": 60
}
```

### Configuration by Environment

**Development** (lenient):
```json
{
  "RateLimiting": {
    "Enabled": false
  }
}
```

**Staging** (moderate):
```json
{
  "RateLimiting": {
    "GlobalRequestsPerMinute": 200,
    "AuthenticatedMultiplier": 5
  }
}
```

**Production** (strict):
```json
{
  "RateLimiting": {
    "GlobalRequestsPerMinute": 50,
    "AuthenticatedMultiplier": 5,
    "EndpointLimits": {
      "/api/mortgages/applications": 20,
      "/api/mortgages/documents": 10
    }
  }
}
```

### Monitoring Rate Limit Violations

Rate limit violations are logged with the following information:
- Remote IP address
- Request path
- Timestamp

Log entries appear as:
```
[13:45:23 WRN] Rate limit exceeded for IP 192.0.2.42 on path /api/mortgages/applications
```

Monitor these logs in production to:
- Identify potential DDoS attacks
- Adjust limits based on legitimate usage patterns
- Block persistently offending IPs at the firewall/WAF level

## Input Validation & Sanitization

All user inputs are validated and sanitized to prevent injection attacks and data corruption.

### Validation Attributes

The `PD.Shared.Validation` namespace provides custom validation attributes:

#### Email Validation
```csharp
[ValidEmail]
public string Email { get; set; }
```

Validates standard email format using `System.Net.Mail.MailAddress`.

#### Phone Number Validation
```csharp
[ValidPhoneNumber]
public string PhoneNumber { get; set; }
```

Accepts formats:
- `555-555-5555`
- `(555) 555-5555`
- `+1-555-555-5555`
- `5555555555`

#### Currency Validation
```csharp
[ValidCurrency(minValue: 1000, maxValue: 1000000)]
public decimal LoanAmount { get; set; }
```

Validates numeric range for loan amounts, deposits, etc.

#### Interest Rate Validation
```csharp
[ValidInterestRate]
public decimal InterestRate { get; set; }
```

Ensures interest rates are between 0.1% and 25%.

### Sanitization Methods

String sanitization is performed using `SanitizationExtensions`:

```csharp
// HTML encode and trim
var cleanName = applicantName.SanitizeString();

// Trim without encoding
var email = emailInput.TrimSafely();

// Remove SQL injection patterns
var searchTerm = userInput.RemoveDangerousCharacters();

// Mask sensitive data for logging
var maskedSSN = ssn.MaskSensitive(showFirst: 0, showLast: 4);

// Validate SSN format
var cleanSSN = ssnInput.SanitizeSSN();

// Check for XSS attempts
if (description.ContainsHarmfulContent())
{
    throw new ValidationException("Input contains potentially harmful content.");
}
```

### Request Validation Pipeline

1. **Model Binding**: ASP.NET Core binds request data to domain models
2. **Attribute Validation**: Custom validation attributes check constraints
3. **Business Logic Validation**: Domain services validate business rules
4. **Sanitization**: Sensitive fields are sanitized before storage/logging

### Example: Mortgage Application Request

```csharp
public sealed record SaveApplicantRequest(
    [ValidEmail]
    string Email,
    
    [ValidPhoneNumber]
    string PhoneNumber,
    
    [MinLength(1), MaxLength(100)]
    string FirstName,
    
    [MinLength(1), MaxLength(100)]
    string LastName
);
```

## Authentication & Authorization

The application uses multiple authentication methods:

### Azure AD (Production)
- Microservice-to-microservice: Azure AD service principals
- User authentication: JWT bearer tokens from Azure AD
- Configuration: `appsettings.json` sections `AzureAd`

### Development Authentication
- Development custom handler: `X-MortgageCustomer` header
- Only enabled in development environment
- Uses hardcoded credentials for testing

### Authorization Policies

| Policy | Description |
|--------|-------------|
| `MortgageCaller` | Authenticated customer or staff member |
| `MortgageStaff` | Staff member with elevated permissions |

Apply policies to controllers:
```csharp
[Authorize("MortgageCaller")]
public class MortgageApplicationsController : ControllerBase { }

[Authorize("MortgageStaff")]
public class StaffActionsController : ControllerBase { }
```

## Sensitive Data Handling

### Data Classification

| Classification | Examples | Handling |
|----------------|----------|----------|
| **Highly Confidential** | SSN, Credit Score, Bank Details | Encrypted at rest and in transit, masked in logs |
| **Confidential** | Names, Addresses, Phone Numbers | Encrypted at rest, logged with PII disclaimer |
| **Internal** | Application Status, Process Logs | Standard encryption, internal access only |
| **Public** | General Product Information | No encryption, can be cached |

### SSN Handling

- **Storage**: Encrypted in database using Azure SQL TDE (Transparent Data Encryption)
- **Transit**: Always transmitted over HTTPS
- **Logging**: Never logged in full; use `MaskSensitive()`:
  ```csharp
  logger.LogInformation("Application submitted for {MaskedSSN}", ssn.MaskSensitive());
  // Output: "Application submitted for ****5678"
  ```
- **API Responses**: Never included in HTTP responses

### Password & Credential Handling

- **API Keys**: Stored in Azure Key Vault, not in source code
- **Configuration**: Use `IConfiguration` to load from Key Vault
- **Never log**: API keys, tokens, or passwords
- **Rotation**: Rotate credentials quarterly

Example:
```csharp
var apiKey = builder.Configuration["ProductService:ApiKey"];
// Use apiKey; never log or expose it
```

### HTTPS Enforcement

- **Production**: HSTS header enforces HTTPS for 1 year
- **Development**: May use HTTP for local testing
- **API Keys**: Always transmitted only over HTTPS
- **Cookies**: Set `Secure` and `HttpOnly` flags

## API Security

### Service-to-Service Communication

#### Mortgage API → Products API
- **Authentication**: API key in `X-Product-Service-Key` header
- **Rate Limiting**: 100 requests/minute
- **Validation**: All requests validated before processing

#### Mortgage API → Eligibility API
- **Authentication**: API key in `X-Eligibility-Service-Key` header
- **Validation**: Fixed-time comparison to prevent timing attacks
- **Logging**: API key usage logged (never the key value itself)

### Request Validation

All API requests are validated:

```csharp
[ApiController]
[Route("api/[controller]")]
public class MortgageApplicationsController : ControllerBase
{
    [HttpPost]
    public async Task<IActionResult> Create([FromBody] SaveApplicantRequest request)
    {
        // Model validation happens automatically
        // Invalid requests return 400 Bad Request with error details
        return Ok(result);
    }
}
```

### Error Handling

API errors are returned in standardized format without exposing sensitive details:

**Production Response (safe):**
```json
{
  "type": "https://example.com/errors/validation-failed",
  "title": "Validation Failed",
  "status": 400,
  "detail": "One or more validation errors occurred."
}
```

**Never expose in production:**
- Stack traces
- Database connection strings
- File paths
- Internal system details

## Vulnerability Disclosure

### Security Vulnerability Process

If you discover a security vulnerability, **do not open a public issue**.

1. **Navigate to the Security Tab** in the GitHub repository
2. **Select "Report a vulnerability"** to open a private security advisory
3. **Provide Details:**
   - Affected component/endpoint
   - Reproduction steps or proof-of-concept (safe)
   - Potential impact (data exposure, service disruption, etc.)
   - Suggested mitigation (optional)
   
4. **Wait for Response**: Maintainers will respond privately and work toward a fix
5. **Coordinated Disclosure**: Do not publicly discuss the vulnerability until a fix is released

### Guidelines

- ❌ Do NOT test vulnerabilities against systems you don't own/authorize
- ❌ Do NOT include real customer data, passwords, or tokens in reports
- ❌ Do NOT publish exploits or detailed instructions
- ✅ DO provide sufficient technical detail for remediation
- ✅ DO be patient and professional in communications
- ✅ DO credit the reporter when the vulnerability is fixed

### Scope

This security policy applies to:
- The main Mortgage Processing Application
- All APIs: Mortgages, Products, Eligibility
- Authentication and authorization mechanisms
- Data protection and encryption

### Out of Scope

- Security research on demonstration data
- Configuration vulnerabilities in environments outside our control
- Third-party library vulnerabilities (report to upstream projects)
- Social engineering attacks

## Incident Response

### Detection

Security incidents are detected through:
- **Log Analysis**: Rate limit violations, authentication failures
- **Monitoring Alerts**: Unusual traffic patterns, failed requests
- **User Reports**: Unexpected access or data anomalies
- **Vulnerability Scans**: Automated security scanning tools

### Response Steps

1. **Assess Impact**: Determine what systems/data were affected
2. **Contain the Threat**: Disable compromised accounts, block IPs if needed
3. **Notify Stakeholders**: Inform team members and affected users
4. **Collect Evidence**: Preserve logs and audit trails for investigation
5. **Remediate**: Apply patches, update configurations, change credentials
6. **Document**: Record the incident, root cause, and preventive measures

### Post-Incident

- Review and update security controls
- Conduct root cause analysis
- Identify patterns in historical logs
- Update documentation and runbooks
- Schedule team security training if needed

## Compliance & Standards

This application implements security measures aligned with:

- **OWASP Top 10**: Protection against common web vulnerabilities
- **CWE/SANS Top 25**: Defense against critical security weaknesses
- **Microsoft Security Best Practices**: For Azure integration
- **NIST Cybersecurity Framework**: Risk management approach

## References

- [OWASP Security Headers](https://owasp.org/www-project-secure-headers/)
- [MDN Web Security](https://developer.mozilla.org/en-US/docs/Web/Security)
- [CWE/SANS Top 25](https://cwe.mitre.org/top25/)
- [NIST Cybersecurity Framework](https://www.nist.gov/cyberframework/)
- [Microsoft Security Best Practices](https://docs.microsoft.com/en-us/security/)

---

**Last Updated**: 2026-12-04  
**Version**: 1.0  
**Maintained By**: Security Team
