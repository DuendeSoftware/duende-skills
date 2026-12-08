# Pushed Authorization Requests: required globally (5 min), `banking_app` at 15 min

PAR (RFC 9126) moves the authorize parameters from the browser URL to a back-channel POST to `/connect/par`. The client authenticates there and gets back a short-lived `request_uri`, then redirects the browser to `/connect/authorize?client_id=...&request_uri=urn:...`. This keeps the parameters from leaking or being tampered with, keeps URLs short, and is required by FAPI 2.0.

PAR needs IdentityServer ≥ 7.0 and is available in Lite, Standard, Advanced and Custom (and legacy Business/Enterprise, but not legacy Starter). You're on 8.0.

## Program.cs

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
    {
        // Every client must use PAR
        options.PushedAuthorization.Required = true;

        // Lifetime of a pushed request, in SECONDS (int, not TimeSpan). Default 600.
        options.PushedAuthorization.Lifetime = 300; // 5 minutes

        // Keep redirect URIs strictly pre-registered (default)
        options.PushedAuthorization.AllowUnregisteredPushedRedirectUris = false;
    })
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

var app = builder.Build();
app.UseIdentityServer();
app.UseAuthorization();
app.Run();
```

## Client `banking_app`

```csharp
new Client
{
    ClientId = "banking_app",
    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    ClientSecrets = { new Secret("banking_secret".Sha256()) },
    RedirectUris = { "https://banking.example.com/signin-oidc" },
    AllowedScopes = { "openid", "profile", "api1" },
    AllowOfflineAccess = true,

    RequirePushedAuthorization = true,   // already enforced globally; explicit for clarity
    PushedAuthorizationLifetime = 900    // 15 minutes, overrides the global 300 s
}
```

Notes:
- `PushedAuthorizationLifetime` is a nullable int in seconds. `null` means the global `Lifetime` applies.
- Because `Required = true` is global, **all** authorization-code clients (including the existing `web_app`) must now use PAR, or their authorize requests will be rejected. `machine_client` (client credentials) doesn't use the authorize endpoint, so it isn't affected.
- Keep lifetimes short. 15 minutes is reasonable when users go through MFA or consent and need more time.

## Client side (ASP.NET Core .NET 9+)

```csharp
.AddOpenIdConnect("oidc", options =>
{
    options.Authority = "https://identity.example.com";
    options.ClientId = "banking_app";
    options.ClientSecret = "banking_secret";
    options.ResponseType = "code";
    options.PushedAuthorizationBehavior = PushedAuthorizationBehavior.Require; // default is UseIfAvailable
});
```
