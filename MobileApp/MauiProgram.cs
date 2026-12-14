using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Options;
using CommunityToolkit.Maui;
using Syncfusion.Maui.Toolkit.Hosting;
using UraniumUI;
using MobileData.Data;
using MobileApp.ViewModels;
using MobileApp.Services;
using MobileApp.Views;
using MobileApp.Configuration;
using System.Reflection;
using MauiIcons.Material;
using ZXing.Net.Maui.Controls;

namespace MobileApp
{
    public static class MauiProgram
    {
        [System.Diagnostics.CodeAnalysis.UnconditionalSuppressMessage(
            "Interoperability",
            "CA1416:Validate platform compatibility",
            Justification = "Shipped app is Android-only; net10.0 is a test-reference TFM without a platform identifier.")]
        public static MauiApp CreateMauiApp()
        {
            var builder = MauiApp.CreateBuilder();

            builder
                .UseMauiApp<App>()
                .ConfigureSyncfusionToolkit()
                .ConfigureFonts(fonts =>
                {
                    fonts.AddFont("OpenSans-Regular.ttf", "OpenSansRegular");
                    fonts.AddFont("OpenSans-Semibold.ttf", "OpenSansSemibold");
                })
                .UseMauiCommunityToolkit()
                .UseUraniumUI()
                .UseUraniumUIMaterial()
                .UseMaterialMauiIcons()
                .UseBarcodeReader();

            // ────────────────────────────────────────────────────────────────
            // Load Configuration from appsettings.json
            // ────────────────────────────────────────────────────────────────
            var assembly = Assembly.GetExecutingAssembly();
            using var stream = assembly.GetManifestResourceStream("MobileApp.appsettings.json");
            
            if (stream != null)
            {
                var config = new ConfigurationBuilder()
                    .AddJsonStream(stream)
                    .Build();
                
                // Bind ApiSettings from configuration
                builder.Services.Configure<ApiSettings>(config.GetSection("ApiSettings"));
            }
            else
            {
                // Hosted API URL: set ApiSettings:PrimaryApiUrl in MobileApp/appsettings.json
                // (embedded in the APK). Do not hardcode production hosts elsewhere.
                builder.Services.Configure<ApiSettings>(options =>
                {
                    options.PrimaryApiUrl = "https://mugassetapi.runasp.net/";
                    options.FallbackApiUrl = "https://localhost:7135/";
                    options.RequestTimeout = 30;
                });
            }

            // ────────────────────────────────────────────────────────────────
            // Register SQLite + EF Core DbContext with real app data path
            // ────────────────────────────────────────────────────────────────
            string dbPath = Path.Combine(FileSystem.AppDataDirectory, "AssetTagOffline.db3");

            builder.Services.AddDbContext<LocalDbContext>((serviceProvider, options) =>
            {
                options.UseSqlite(
                    $"Data Source={dbPath};Cache=Shared",
                    sqliteOptions =>
                    {
                        sqliteOptions.CommandTimeout(30);
                    }
                );

#if DEBUG
                options.EnableSensitiveDataLogging();
                options.EnableDetailedErrors();
#endif
            });

            // Register the dbPath as a singleton so LocalDbContext can resolve it
            builder.Services.AddSingleton(dbPath);

            // ────────────────────────────────────────────────────────────────
            // Register background service to apply migrations (non-blocking)
            // ────────────────────────────────────────────────────────────────
            builder.Services.AddSingleton<MigrationBackgroundService>();

            // ────────────────────────────────────────────────────────────────
            // Register HttpClient and Services
            // ────────────────────────────────────────────────────────────────
            builder.Services.AddTransient<TokenRefreshHandler>();
            builder.Services.AddSingleton<ApiEndpointSelector>();
            builder.Services.AddTransient<ApiEndpointHandler>();
            builder.Services.AddSingleton<ISecureStorageService, MauiSecureStorageService>();
            builder.Services.AddSingleton<INetworkAccessService, MauiNetworkAccessService>();
            
            // Register AuthService as Singleton with HttpClient and Configuration
            builder.Services.AddSingleton<IAuthService, AuthService>();
            
            // Register API HttpClient with TokenRefreshHandler for authenticated requests
            // Configure BaseAddress using injected ApiSettings
            builder.Services.AddHttpClient("ApiClient", (sp, client) =>
            {
                var settings = sp.GetRequiredService<IOptions<ApiSettings>>().Value;
                client.BaseAddress = new Uri(settings.PrimaryApiUrl);
                client.Timeout = TimeSpan.FromSeconds(settings.RequestTimeout);
            })
            .AddHttpMessageHandler<TokenRefreshHandler>()
            .AddHttpMessageHandler<ApiEndpointHandler>();

            builder.Services.AddHttpClient("AuthClient", (sp, client) =>
            {
                var settings = sp.GetRequiredService<IOptions<ApiSettings>>().Value;
                client.BaseAddress = new Uri(settings.PrimaryApiUrl);
                client.Timeout = TimeSpan.FromSeconds(settings.RequestTimeout);
            })
            .AddHttpMessageHandler<ApiEndpointHandler>();

            // Health pings must not use ApiEndpointHandler — it rewrites primary
            // URIs to the current fallback and then looks like primary is up.
            builder.Services.AddHttpClient("HealthClient", client =>
            {
                client.Timeout = TimeSpan.FromSeconds(3);
            });

            // ────────────────────────────────────────────────────────────────
            // Register Services for dependency injection
            // ────────────────────────────────────────────────────────────────
            // Register NavigationService as Singleton (single instance for app lifetime)
            builder.Services.AddSingleton<INavigationService, NavigationService>();
            
            // Singleton services: each creates a short-lived DI scope per DB/HTTP op.
            // Must be Singleton so tab ViewModels and BackgroundSync share one SyncService queue.
            builder.Services.AddSingleton<ISyncService, SyncService>();
            builder.Services.AddSingleton<IAssetService, AssetService>();
            builder.Services.AddSingleton<ILocationService, LocationService>();
            builder.Services.AddSingleton<IBarcodeScannerService, BarcodeScannerService>();
            
            // Register BackgroundSyncService as Singleton (runs for app lifetime)
            builder.Services.AddSingleton<BackgroundSyncService>();
            
            // Register VersionCheckService as Singleton (lightweight, stateless service)
            builder.Services.AddSingleton<IVersionCheckService, VersionCheckService>();

            // ────────────────────────────────────────────────────────────────
            // Register ViewModels for dependency injection
            // ────────────────────────────────────────────────────────────────
            // PERFORMANCE OPTIMIZATION: Register ViewModels as Singleton for instant navigation
            // Singleton ViewModels are created once and reused, eliminating recreation delays
            // State is managed through proper initialization methods (OnAppearing/InitializeAsync)
            builder.Services.AddSingleton<MainPageViewModel>();
            builder.Services.AddSingleton<InventoryViewModel>();
            builder.Services.AddSingleton<LocationsViewModel>();
            builder.Services.AddSingleton<SettingsViewModel>();
            
            // Transient ViewModels for add/edit pages
            builder.Services.AddTransient<AddLocationViewModel>();
            builder.Services.AddTransient<EditLocationViewModel>();
            builder.Services.AddTransient<AddAssetViewModel>();
            
            // Login/Splash are transient as they're only used once per session
            builder.Services.AddTransient<LoginViewModel>();
            builder.Services.AddTransient<SplashScreenViewModel>();

            // ────────────────────────────────────────────────────────────────
            // Register Pages for dependency injection
            // ────────────────────────────────────────────────────────────────
            // PERFORMANCE OPTIMIZATION: Register Pages as Singleton for instant navigation
            // Singleton pages are created once and cached by Shell, providing instant navigation
            // This is the recommended approach for tab-based navigation in .NET MAUI
            builder.Services.AddSingleton<MainPage>();
            builder.Services.AddSingleton<InventoryPage>();
            builder.Services.AddSingleton<LocationsPage>();
            builder.Services.AddSingleton<SettingsPage>();
            
            // Transient Pages for add/edit
            builder.Services.AddTransient<AddLocationPage>();
            builder.Services.AddTransient<EditLocationPage>();
            builder.Services.AddTransient<AddAssetPage>();
            builder.Services.AddTransient<BarcodeScannerPage>();
            builder.Services.AddTransient<PasswordPromptPage>();
            
            // Login/Splash pages are transient as they're used once per session
            builder.Services.AddTransient<LoginPage>();
            builder.Services.AddTransient<SplashScreen>();
            
            // Register AppShell for dependency injection
            builder.Services.AddSingleton<AppShell>();

            // ────────────────────────────────────────────────────────────────
            // Logging
            // ────────────────────────────────────────────────────────────────
#if DEBUG
            builder.Logging.AddDebug();
#endif
            // Optional: Add file logging for production crash reports
            // builder.Logging.AddFileLogger(options => { ... });

            return builder.Build();
        }
    }

    // ────────────────────────────────────────────────────────────────────────
    // Non-blocking background migration service
    // Runs migrations in background without blocking app startup
    // ────────────────────────────────────────────────────────────────────────
    public class MigrationBackgroundService
    {
        private readonly IServiceProvider _serviceProvider;
        private readonly ILogger<MigrationBackgroundService> _logger;
        private readonly object _migrationLock = new();
        private Task? _migrationTask;

        public MigrationBackgroundService(
            IServiceProvider serviceProvider,
            ILogger<MigrationBackgroundService> logger)
        {
            _serviceProvider = serviceProvider;
            _logger = logger;
            
            // Start migration in background immediately (non-blocking)
            _migrationTask = Task.Run(RunMigrationsAsync);
        }

        private async Task RunMigrationsAsync()
        {
            try
            {
                // Small delay to let app UI initialize first
                await Task.Delay(100);
                
                using var scope = _serviceProvider.CreateScope();
                var dbContext = scope.ServiceProvider.GetRequiredService<LocalDbContext>();

                // Check if there are pending migrations before running
                var pendingMigrations = await dbContext.Database.GetPendingMigrationsAsync();
                
                if (pendingMigrations.Any())
                {
                    _logger.LogInformation("Applying {Count} pending database migrations in background... Path: {DbPath}",
                        pendingMigrations.Count(),
                        Path.Combine(FileSystem.AppDataDirectory, "AssetTagOffline.db3"));

                    await dbContext.Database.MigrateAsync();

                    _logger.LogInformation("Database migrations applied successfully.");
                }
                else
                {
                    _logger.LogInformation("Database is up to date. No migrations needed.");
                }
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Failed to apply database migrations in background.");
                throw; // Surface failure to WaitForCompletionAsync callers
            }
        }

        /// <summary>
        /// Await until migrations finish (success or fault). A faulted attempt is
        /// replaced so splash Retry actually re-runs MigrateAsync.
        /// </summary>
        public async Task WaitForCompletionAsync()
        {
            Task task;
            lock (_migrationLock)
            {
                if (_migrationTask == null || _migrationTask.IsFaulted || _migrationTask.IsCanceled)
                    _migrationTask = Task.Run(RunMigrationsAsync);

                task = _migrationTask;
            }

            try
            {
                await task;
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Migration task completed with error while waiting.");
                throw;
            }
        }
    }
}