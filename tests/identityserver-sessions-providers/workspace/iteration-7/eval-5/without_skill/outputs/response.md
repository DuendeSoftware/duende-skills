# Custom Google dynamic provider type

## 1. Model

```csharp
using Duende.IdentityServer.Models;

public class GoogleIdentityProvider : IdentityProvider
{
    public const string ProviderType = "google";

    public GoogleIdentityProvider() : base(ProviderType) { }

    public GoogleIdentityProvider(IdentityProvider other) : base(ProviderType, other) { }

    public string? ClientId
    {
        get => this["ClientId"];
        set => this["ClientId"] = value;
    }

    public string? ClientSecret
    {
        get => this["ClientSecret"];
        set => this["ClientSecret"] = value;
    }
}
```

The values are stored in the `Properties` dictionary of the base `IdentityProvider`, so the EF store keeps them without any schema change.

## 2. Options configurator

```csharp
using Duende.IdentityServer.Hosting.DynamicProviders;
using Microsoft.AspNetCore.Authentication.Google;
using Microsoft.AspNetCore.Http;

public class GoogleDynamicConfigureOptions
    : ConfigureAuthenticationOptions<GoogleOptions, GoogleIdentityProvider>
{
    public GoogleDynamicConfigureOptions(
        IHttpContextAccessor httpContextAccessor,
        ILogger<GoogleDynamicConfigureOptions> logger)
        : base(httpContextAccessor, logger) { }

    protected override void Configure(ConfigureAuthenticationContext<GoogleOptions, GoogleIdentityProvider> context)
    {
        var provider = context.IdentityProvider;
        var options = context.AuthenticationOptions;

        options.ClientId = provider.ClientId!;
        options.ClientSecret = provider.ClientSecret!;
        options.SignInScheme = context.DynamicProviderOptions.SignInScheme;
        options.CallbackPath = context.PathPrefix + "/signin";
    }
}
```

## 3. Program.cs

```csharp
builder.Services.AddIdentityServer()
    // ... resources, clients ...
    .AddConfigurationStore(o => o.ConfigureDbContext = b => b.UseSqlServer(connectionString))
    .AddIdentityProviderStoreCache<Duende.IdentityServer.EntityFramework.Stores.IdentityProviderStore>();

// Register the provider type: handler + options + model
builder.Services.ConfigureOptions<GoogleDynamicConfigureOptions>();
builder.Services.AddIdentityServer().Services
    .Configure<Duende.IdentityServer.Configuration.IdentityServerOptions>(o =>
        o.DynamicProviders.AddProviderType<GoogleHandler, GoogleOptions, GoogleIdentityProvider>(
            GoogleIdentityProvider.ProviderType));
```

Or, more directly:

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.DynamicProviders.AddProviderType<GoogleHandler, GoogleOptions, GoogleIdentityProvider>("google");
});
builder.Services.ConfigureOptions<GoogleDynamicConfigureOptions>();
```

You can remove the static `.AddGoogle(...)` registration.

## 4. Seed from the existing appsettings values

```csharp
using var scope = app.Services.CreateScope();
var db = scope.ServiceProvider.GetRequiredService<ConfigurationDbContext>();
if (!db.IdentityProviders.Any(p => p.Scheme == "Google"))
{
    var google = new GoogleIdentityProvider
    {
        Scheme = "Google",
        DisplayName = "Google",
        Enabled = true,
        ClientId = builder.Configuration["ExternalProviders:Google:ClientId"],
        ClientSecret = builder.Configuration["ExternalProviders:Google:ClientSecret"]
    };
    db.IdentityProviders.Add(google.ToEntity());
    db.SaveChanges();
}
```

Register `https://<host>/federation/Google/signin` as the redirect URI in the Google console. Secrets are stored in plain text in the provider properties, so restrict database access or encrypt the values.
