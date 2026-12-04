# Security Hardening Implementation Guide

This guide explains the security hardening measures implemented for the Mortgage Processing Application.

## Overview

The security implementation includes five main components:

1. **Security Headers Middleware** - Protects against common web vulnerabilities
2. **CORS Configuration** - Controls cross-origin resource sharing
3. **Rate Limiting** - Prevents abuse and denial-of-service attacks
4. **Input Validation & Sanitization** - Protects against injection attacks
5. **Security Documentation** - References and best practices

## 1. Security Headers Middleware

### Location
- `PD.Shared/Middleware/SecurityHeadersMiddleware.cs`

### Features
Automatically adds 9 security headers to all HTTP responses:
- **Content-Security-Policy** - Prevents XSS attacks
- **X-Content-Type-Options** - Prevents MIME type sniffing
- **X-Frame-Options** - Prevents clickjacking
- **X-XSS-Protection** - Legacy XSS protection
- **Strict-Transport-Security** - Enforces HTTPS
- **Referrer-Policy** - Controls referrer information
- **Permissions-Policy** - Disables sensitive APIs
- **X-Permitted-Cross-Domain-Policies** - Prevents cross-domain access

### Configuration
Added to all APIs in `Program.cs`:

```csharp
// Before other middleware
app.UseSecurityHeaders();
```

## 2. CORS Configuration

### Location
- `PD.Shared/Middleware/CorsConfigurationExtensions.cs`

### Features
- Environment-specific origin whitelisting
- Per-environment configuration override
- Support for custom headers and methods
- Pre-flight request handling

### Configuration
Configured in `appsettings.json`:

```json
{
  "CorsSettings": {
    "Enabled": true,
    "AllowedOrigins": ["https://example.com"],
    "AllowedMethods": ["GET", "POST", "PUT", "DELETE", "OPTIONS"],
    "AllowedHeaders": ["Content-Type", "Authorization"],
    "ExposedHeaders": ["Retry-After"],
    "AllowCredentials": false,
    "MaxAge": 3600
  }
}
```

### Setup in APIs
```csharp
builder.Services.AddMortgageApiCors(builder.Configuration);
app.UseMortgageApiCors(builder.Configuration);
```

## 3. Rate Limiting

### Location
- `PD.Shared/Configuration/RateLimitingConfiguration.cs`

### Features
- IP-based global rate limiting
- Higher limits for authenticated users
- Per-endpoint custom limits
- Health check bypass
- Automatic Retry-After headers
- Request logging for violations

### Configuration
Configured in `appsettings.json`:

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

### Setup in APIs
```csharp
builder.Services.AddMortgageApiRateLimiting(builder.Configuration);
app.UseRateLimiter();
```

## 4. Input Validation & Sanitization

### Location
- `PD.Shared/Validation/SanitizationExtensions.cs`

### Validation Attributes

#### Email Validation
```csharp
[ValidEmail]
public string Email { get; set; }
```

#### Phone Number Validation
Accepts: 555-555-5555, (555) 555-5555, +1-555-555-5555, 5555555555
```csharp
[ValidPhoneNumber]
public string PhoneNumber { get; set; }
```

#### Currency Validation
```csharp
[ValidCurrency(minValue: 1000, maxValue: 1000000)]
public decimal LoanAmount { get; set; }
```

#### Interest Rate Validation
```csharp
[ValidInterestRate]
public decimal InterestRate { get; set; }
```

### Sanitization Methods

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
    throw new ValidationException("Input contains harmful content");
}
```

## Configuration by Environment

### Development
- CORS: Enabled with localhost origins
- Rate Limiting: Disabled (lenient)
- Security Headers: Enabled (but can be customized)
- Authentication: Development handler allowed

### Production
- CORS: Enabled with specific production origins only
- Rate Limiting: Enabled with strict limits
- Security Headers: Enabled (strict mode)
- Authentication: Azure AD required

## Files Created

### Middleware & Configuration
- `PD.Shared/Middleware/SecurityHeadersMiddleware.cs`
- `PD.Shared/Middleware/CorsConfigurationExtensions.cs`
- `PD.Shared/Configuration/RateLimitingConfiguration.cs`
- `PD.Shared/Validation/SanitizationExtensions.cs`

### Documentation
- `docs/SECURITY_HARDENING.md` - Comprehensive security guide
- `docs/SECURITY_IMPLEMENTATION_README.md` - This file

### Configuration Files
- `PD.Mortgages.Api/appsettings.json` - Base configuration
- `PD.Mortgages.Api/appsettings.Development.json` - Development settings
- `PD.Mortgages.Api/appsettings.Production.json` - Production settings
- `PD.Products.Api/appsettings.json` - Base configuration
- `PD.Products.Api/appsettings.Development.json` - Development settings
- `PD.Products.Api/appsettings.Production.json` - Production settings
- `PD.Eligibility.Api/appsettings.json` - Base configuration
- `PD.Eligibility.Api/appsettings.Development.json` - Development settings
- `PD.Eligibility.Api/appsettings.Production.json` - Production settings

### Tests
- `tests/PD.Security.Tests/SecurityHeadersAndValidationTests.cs` - Comprehensive security tests

## Program.cs Changes

### All API Projects
Added imports:
```csharp
using PD.Shared.Middleware;
using PD.Shared.Configuration;
```

Added service registration:
```csharp
builder.Services.AddMortgageApiCors(builder.Configuration);
builder.Services.AddMortgageApiRateLimiting(builder.Configuration);
```

Added middleware:
```csharp
app.UseSecurityHeaders();
app.UseMortgageApiCors(builder.Configuration);
app.UseRateLimiter();
```

Updated health check mappings:
```csharp
.AllowAnonymous()
.DisableRateLimiting()
```

## Testing

### Security Header Tests
```bash
dotnet test tests/PD.Security.Tests/ -v m
```

Tests verify:
- All required security headers present
- Correct header values
- No Server headers exposed
- Headers present on all endpoints

### Rate Limiting Tests
Tests verify:
- Health endpoints not rate limited
- 429 responses when limit exceeded
- Retry-After headers included

### Validation Tests
Tests verify:
- Email format validation
- Phone number format validation
- SSN validation and sanitization
- XSS detection
- SQL injection pattern removal

## Deployment Considerations

### HTTPS Enforcement
Ensure all production instances use HTTPS. The HSTS header enforces this for 1 year.

### API Key Management
- Store API keys in Azure Key Vault
- Never commit secrets to source code
- Use `IConfiguration` to load from Key Vault

### Monitoring
Monitor these logs in production:
```
[WRN] Rate limit exceeded for IP {RemoteIp} on path {Path}
[ERR] Validation failed: {Message}
```

### Regular Updates
- Review and update security headers quarterly
- Monitor OWASP recommendations
- Update rate limiting based on traffic patterns
- Review CORS origins regularly

## Troubleshooting

### CORS Errors
If requests are blocked by CORS:
1. Check the requesting origin in the error
2. Add to `AllowedOrigins` in appsettings.json
3. Restart the application

### Rate Limiting Issues
If legitimate requests are being rate limited:
1. Check IP address (may be behind proxy)
2. Adjust `GlobalRequestsPerMinute` or endpoint limits
3. Increase `AuthenticatedMultiplier` for authenticated endpoints

### Security Header Issues
If security headers are blocked or cause issues:
1. Review the specific header requirement
2. Update CSP if external resources are needed
3. Consider content negotiation for different client types

## References

- [OWASP Security Headers](https://owasp.org/www-project-secure-headers/)
- [CWE/SANS Top 25](https://cwe.mitre.org/top25/)
- [NIST Cybersecurity Framework](https://www.nist.gov/cyberframework/)
- [Microsoft Security Best Practices](https://docs.microsoft.com/security/)

## Support

For security concerns or questions about the implementation, refer to:
1. `docs/SECURITY_HARDENING.md` - Detailed security documentation
2. The specific middleware/configuration class comments
3. The test files for usage examples
