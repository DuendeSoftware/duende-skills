# Custom dynamic provider type: Google

Dynamic providers need the Advanced or Custom Edition (or legacy Enterprise).

## 1. GoogleIdentityProvider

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

The values are stored in the provider's property bag, so the EF store persists them without schema changes.

## 2. ConfigureAuthenticationOptions mapping

```csharp
using Duende.IdentityServer.Hosting.DynamicProviders;
using Microsoft.AspNetCore.Authentication.Google;

public class GoogleDynamicConfigureOptions
    : ConfigureAuthenticationOptions<GoogleOptions, GoogleIdentityProvider>
{
    public GoogleDynamicConfigureOptions(IHttpContextAccessor httpContextAccessor,
        ILogger<GoogleDynamicConfigureOptions> logger) : base(httpContextAccessor, logger) { }

    protected override void Configure(
        ConfigureAuthenticationContext<GoogleOptions, GoogleIdentityProvider> context)
    {
        var provider = context.IdentityProvider;
        var options = context.AuthenticationOptions;

        options.ClientId = provider.ClientId!;
        options.ClientSecret = provider.ClientSecret!;
        options.SignInScheme = context.DynamicProviderOptions.SignInScheme;
        options.CallbackPath = context.PathPrefix + "/signin"; // /federation/{scheme}/signin
    }
}
```

## 3. Program.cs

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;
using Microsoft.AspNetCore.Authentication.Google;

builder.Services.AddIdentityServer(options =>
    {
        options.DynamicProviders
            .AddProviderType<GoogleHandler, GoogleOptions, GoogleIdentityProvider>(
                GoogleIdentityProvider.ProviderType);
    })
    .AddInMemoryIdentityResources(/* ... */)
    .AddInMemoryApiScopes(/* ... */)
    .AddInMemoryClients(/* ... */)
    // Seed a Google provider from existing appsettings values
    .AddInMemoryIdentityProviders(new IdentityProvider[]
    {
        new GoogleIdentityProvider
        {
            Scheme = "Google",
            DisplayName = "Google",
            Enabled = true,
            ClientId = builder.Configuration["ExternalProviders:Google:ClientId"],
            ClientSecret = builder.Configuration["ExternalProviders:Google:ClientSecret"]
        }
    });

builder.Services.ConfigureOptions<GoogleDynamicConfigureOptions>();

// Remove the static .AddGoogle("Google", ...) registration to avoid a scheme-name clash.
builder.Services.AddAuthentication()
    .AddOpenIdConnect("EntraId", "Microsoft Entra ID", options => { /* unchanged */ });
```

With the EF configuration store, add the provider as an entity instead. Set `Type = "google"` and put `ClientId` and `ClientSecret` in its properties, for example `new GoogleIdentityProvider { ... }.ToEntity()`. Then add `.AddConfigurationStoreCache()`.

## Notes
- In Google Cloud Console, register the redirect URI `https://<host>/federation/Google/signin`.
- If you use Spaces (8.1), register custom types with `AddDynamicProvider`, and don't replace IdentityServer's `IOptionsMonitorCache<TOptions>`.
- Secrets in the store are recoverable, so protect the database and keep real secrets out of `appsettings.json` (use user secrets or Key Vault).
