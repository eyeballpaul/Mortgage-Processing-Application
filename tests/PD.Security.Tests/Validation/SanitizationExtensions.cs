using System.ComponentModel.DataAnnotations;
using System.Text.RegularExpressions;
using System.Web;

namespace PD.ServiceDefaults.Validation;

/// <summary>
/// Custom validation attributes for security and data integrity.
/// </summary>

/// <summary>
/// Validates that a string contains a valid email address.
/// </summary>
[AttributeUsage(AttributeTargets.Property | AttributeTargets.Parameter)]
public sealed class ValidEmailAttribute : ValidationAttribute
{
    protected override ValidationResult? IsValid(object? value, ValidationContext validationContext)
    {
        if (value is null)
            return ValidationResult.Success;

        if (value is not string email || string.IsNullOrWhiteSpace(email))
            return new ValidationResult("Email is required.");

        try
        {
            var addr = new System.Net.Mail.MailAddress(email);
            if (addr.Address != email.Trim())
                return new ValidationResult("Email format is invalid.");
            
            return ValidationResult.Success;
        }
        catch
        {
            return new ValidationResult("Email format is invalid.");
        }
    }
}

/// <summary>
/// Validates that a phone number is in a valid format.
/// Accepts: +1-555-555-5555, (555) 555-5555, 555-555-5555, 5555555555
/// </summary>
[AttributeUsage(AttributeTargets.Property | AttributeTargets.Parameter)]
public sealed class ValidPhoneNumberAttribute : ValidationAttribute
{
    // Pattern allows: +1-555-555-5555, (555) 555-5555, 555-555-5555, 5555555555
    private static readonly Regex PhonePattern = new(@"^(\+?1[-.\s]?)?\(?([0-9]{3})\)?[-.\s]?([0-9]{3})[-.\s]?([0-9]{4})$", 
        RegexOptions.Compiled);

    protected override ValidationResult? IsValid(object? value, ValidationContext validationContext)
    {
        if (value is null)
            return ValidationResult.Success;

        if (value is not string phone || string.IsNullOrWhiteSpace(phone))
            return new ValidationResult("Phone number is required.");

        if (!PhonePattern.IsMatch(phone))
            return new ValidationResult("Phone number format is invalid. Use formats like: 555-555-5555, (555) 555-5555, or 5555555555");

        return ValidationResult.Success;
    }
}

/// <summary>
/// Validates that a currency amount is positive and within reasonable bounds.
/// </summary>
[AttributeUsage(AttributeTargets.Property | AttributeTargets.Parameter)]
public sealed class ValidCurrencyAttribute : ValidationAttribute
{
    private readonly decimal _minValue;
    private readonly decimal _maxValue;

    public ValidCurrencyAttribute(double minValue = 0, double maxValue = 10000000)
    {
        _minValue = (decimal)minValue;
        _maxValue = (decimal)maxValue;
    }

    protected override ValidationResult? IsValid(object? value, ValidationContext validationContext)
    {
        if (value is null)
            return ValidationResult.Success;

        if (value is not (decimal or double))
            return new ValidationResult("Currency amount must be a numeric value.");

        var amount = Convert.ToDecimal(value);

        if (amount < _minValue)
            return new ValidationResult($"Currency amount must be at least {_minValue:C}.");

        if (amount > _maxValue)
            return new ValidationResult($"Currency amount cannot exceed {_maxValue:C}.");

        return ValidationResult.Success;
    }
}

/// <summary>
/// Validates that an interest rate is in a reasonable range.
/// </summary>
[AttributeUsage(AttributeTargets.Property | AttributeTargets.Parameter)]
public sealed class ValidInterestRateAttribute : ValidationAttribute
{
    // Reasonable bounds for mortgage interest rates (percentage)
    private const decimal MinRate = 0.1m;
    private const decimal MaxRate = 25m;

    protected override ValidationResult? IsValid(object? value, ValidationContext validationContext)
    {
        if (value is null)
            return ValidationResult.Success;

        if (value is not (decimal or double))
            return new ValidationResult("Interest rate must be a numeric value.");

        var rate = Convert.ToDecimal(value);

        if (rate < MinRate || rate > MaxRate)
            return new ValidationResult($"Interest rate must be between {MinRate}% and {MaxRate}%.");

        return ValidationResult.Success;
    }
}

/// <summary>
/// String sanitization extension methods for input security.
/// </summary>
public static class SanitizationExtensions
{
    /// <summary>
    /// Trims and HTML-encodes a string to prevent XSS attacks.
    /// </summary>
    public static string? SanitizeString(this string? input)
    {
        if (string.IsNullOrWhiteSpace(input))
            return input;

        return HttpUtility.HtmlEncode(input.Trim());
    }

    /// <summary>
    /// Trims a string without encoding (use when HTML encoding is not needed).
    /// </summary>
    public static string? TrimSafely(this string? input)
    {
        return string.IsNullOrWhiteSpace(input) ? input : input.Trim();
    }

    /// <summary>
    /// Removes potentially dangerous characters from a string (SQL injection prevention).
    /// </summary>
    public static string? RemoveDangerousCharacters(this string? input)
    {
        if (string.IsNullOrWhiteSpace(input))
            return input;

        // Remove common SQL injection patterns and other dangerous sequences
        var dangerous = new[] { ";", "--", "/*", "*/", "xp_", "sp_", "'", "\"", "\0" };
        
        var result = input;
        foreach (var pattern in dangerous)
        {
            result = result.Replace(pattern, "", StringComparison.OrdinalIgnoreCase);
        }

        return result.Trim();
    }

    /// <summary>
    /// Masks sensitive information (like SSN or credit card) for logging purposes.
    /// </summary>
    public static string MaskSensitive(this string? input, int showFirst = 0, int showLast = 4)
    {
        if (string.IsNullOrWhiteSpace(input))
            return "***";

        input = input.Trim();
        if (input.Length <= showFirst + showLast)
            return "***";

        var visible = input[..showFirst] + new string('*', input.Length - showFirst - showLast) + input[^showLast..];
        return visible;
    }

    /// <summary>
    /// Validates and sanitizes an SSN (removes formatting, checks length).
    /// Returns null if invalid.
    /// </summary>
    public static string? SanitizeSSN(this string? input)
    {
        if (string.IsNullOrWhiteSpace(input))
            return null;

        // Remove common SSN formatting
        var ssn = Regex.Replace(input, @"[^\d]", "");

        // SSN must be 9 digits
        if (ssn.Length != 9)
            return null;

        // Additional SSN validation rules
        // Invalid SSNs: all zeros, 666, or first 3 digits are 000-003, 666, or 900-999
        if (ssn == "000000000" || ssn == "666666666")
            return null;

        var area = int.Parse(ssn[..3]);
        if (area == 0 || area == 666 || area >= 900)
            return null;

        return ssn;
    }

    /// <summary>
    /// Checks if a string contains potentially harmful content.
    /// </summary>
    public static bool ContainsHarmfulContent(this string? input)
    {
        if (string.IsNullOrWhiteSpace(input))
            return false;

        var harmful = new[]
        {
            "<script", "</script>", "javascript:", "onerror=", "onload=", "onclick=", "onmouseover=",
            "eval(", "expression(", "vbscript:", "data:text/html"
        };

        var lowerInput = input.ToLowerInvariant();
        return harmful.Any(pattern => lowerInput.Contains(pattern));
    }
}
