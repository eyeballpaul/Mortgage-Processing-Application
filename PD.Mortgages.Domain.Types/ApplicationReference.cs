using System.Numerics;

namespace PD.Mortgages.Domain.Types;

public static class ApplicationReference
{
    private const string Alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

    public static string Format(Guid id)
    {
        var value = new BigInteger(id.ToByteArray(bigEndian: true), isUnsigned: true, isBigEndian: true);
        Span<char> digits = stackalloc char[26];
        for (var index = digits.Length - 1; index >= 0; index--)
        {
            digits[index] = Alphabet[(int)(value & 31)];
            value >>= 5;
        }
        return $"M-{digits[..5]}-{digits[5..10]}-{digits[10..15]}-{digits[15..20]}-{digits[20..]}";
    }

    public static bool TryParse(string? text, out Guid id)
    {
        text = text?.Trim();
        if (Guid.TryParse(text, out id))
            return true;
        id = default;
        if (text is null || !text.StartsWith("M-", StringComparison.OrdinalIgnoreCase))
            return false;
        var digits = text[2..].Replace("-", "", StringComparison.Ordinal).ToUpperInvariant();
        if (digits.Length != 26)
            return false;
        var value = BigInteger.Zero;
        foreach (var digit in digits)
        {
            var index = Alphabet.IndexOf(digit);
            if (index < 0)
                return false;
            value = (value << 5) | index;
        }
        if (value >= (BigInteger.One << 128))
            return false;
        var encoded = value.ToByteArray(isUnsigned: true, isBigEndian: true);
        Span<byte> bytes = stackalloc byte[16];
        bytes.Clear();
        encoded.CopyTo(bytes[(16 - encoded.Length)..]);
        id = new Guid(bytes, bigEndian: true);
        return true;
    }
}
