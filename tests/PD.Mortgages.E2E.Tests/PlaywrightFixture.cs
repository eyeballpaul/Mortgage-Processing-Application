using System;
using System.Threading.Tasks;
using Microsoft.Playwright;

namespace PD.Mortgages.E2E.Tests;

/// <summary>
/// Base fixture for Playwright E2E tests
/// Manages browser lifecycle and provides page factory
/// 
/// Usage: Inherit from this or use as IAsyncLifetime in test classes
/// </summary>
public sealed class PlaywrightFixture : IAsyncLifetime
{
    private IBrowser? _browser;
    private IBrowserContext? _context;
    private readonly string _baseUrl;
    private readonly bool _headless;

    public PlaywrightFixture(string baseUrl = "http://localhost:5000", bool headless = true)
    {
        _baseUrl = baseUrl;
        _headless = headless;
    }

    public string BaseUrl => _baseUrl;
    public IBrowserContext Context => _context ?? throw new InvalidOperationException("Browser context not initialized");
    public IBrowser Browser => _browser ?? throw new InvalidOperationException("Browser not initialized");

    // ============================================================================
    // IAsyncLifetime Implementation - Runs before/after each test
    // ============================================================================

    public async Task InitializeAsync()
    {
        try
        {
            var playwright = await Playwright.CreateAsync();
            _browser = await playwright.Chromium.LaunchAsync(new BrowserLaunchOptions
            {
                Headless = _headless,
                SlowMo = 100 // Slow down operations for visibility/stability
            });

            _context = await _browser.NewContextAsync(new BrowserNewContextOptions
            {
                // Configure context for testing
                ViewportSize = new ViewportSize { Width = 1280, Height = 720 },
                IgnoreHTTPSErrors = true,
                Locale = "en-GB",
                TimezoneId = "Europe/London"
            });

            // Log network requests for debugging
            _context.Page += (sender, page) =>
            {
                page.Request += (s, request) =>
                {
                    Console.WriteLine($"→ {request.Method} {request.Url}");
                };
                page.Response += (s, response) =>
                {
                    Console.WriteLine($"← {response.Status} {response.Url}");
                };
            };
        }
        catch (Exception ex)
        {
            Console.WriteLine($"Failed to initialize Playwright: {ex.Message}");
            throw;
        }
    }

    public async Task DisposeAsync()
    {
        if (_context != null)
        {
            await _context.CloseAsync();
        }

        if (_browser != null)
        {
            await _browser.CloseAsync();
        }
    }

    /// <summary>
    /// Create a new page (browser tab) for testing
    /// </summary>
    public async Task<IPage> CreatePageAsync()
    {
        var page = await Context.NewPageAsync();
        
        // Set default timeout for all navigation
        page.SetDefaultTimeout(30000);
        page.SetDefaultNavigationTimeout(30000);

        // Log console messages
        page.Console += (sender, msg) =>
        {
            Console.WriteLine($"[{msg.Type}] {msg.Text}");
        };

        // Log page errors
        page.PageError += (sender, error) =>
        {
            Console.WriteLine($"[PAGE ERROR] {error}");
        };

        return page;
    }
}

/// <summary>
/// Collection definition for E2E tests - runs fixtures sequentially to avoid port conflicts
/// </summary>
[CollectionDefinition("E2E Tests", DisableParallelization = true)]
public class E2ETestCollection
{
    // This class has no code, just defines test collection behavior
}
