# Automatic key management: 30-day rotation, 5-day propagation, 7-day retention

Automatic key management is on by default (Standard edition add-on; included in Advanced). You only need to change the `KeyManagement` options.

```csharp
// Program.cs
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
{
    // Explicitly on (this is also the default)
    options.KeyManagement.Enabled = true;

    // A new key becomes the signing key every 30 days
    options.KeyManagement.RotationInterval = TimeSpan.FromDays(30);

    // New keys are published in discovery (JWKS) 5 days before they start signing
    options.KeyManagement.PropagationTime = TimeSpan.FromDays(5);

    // Retired keys stay in discovery for 7 days so older tokens still validate
    options.KeyManagement.RetentionDuration = TimeSpan.FromDays(7);

    // Keep retired keys in the store after retention (they drop out of discovery but are not deleted)
    options.KeyManagement.DeleteRetiredKeys = false;
})
    .AddInMemoryClients(new List<Client>
    {
        new Client
        {
            ClientId = "web-app",
            ClientSecrets = { new Secret("secret".Sha256()) },
            AllowedGrantTypes = GrantTypes.Code,
            RedirectUris = { "https://localhost:5002/signin-oidc" },
            AllowedScopes = { "openid", "profile", "api1" }
        },
        new Client
        {
            ClientId = "machine-client",
            ClientSecrets = { new Secret("secret".Sha256()) },
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            AllowedScopes = { "api1" }
        }
    })
    .AddInMemoryApiScopes(new List<ApiScope>
    {
        new ApiScope("api1", "My API")
    })
    .AddInMemoryIdentityResources(new List<IdentityResource>
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile()
    });

var app = builder.Build();

app.UseIdentityServer();

app.MapGet("/", () => "IdentityServer is running");

app.Run();
```

## How the timeline works

| Phase | Duration |
|---|---|
| Announced | 5 days (`PropagationTime`): in JWKS, not signing yet |
| Signing | 25 days (`RotationInterval` − `PropagationTime`) |
| Retired | 7 days (`RetentionDuration`): in JWKS for validation only |
| After that | Removed from discovery. Because `DeleteRetiredKeys = false`, it stays in the store |

## Notes

- `PropagationTime` (5 days) must be longer than how long clients and APIs cache your JWKS (often 24 hours). Otherwise they may see tokens signed with a key they don't know yet.
- `RetentionDuration` (7 days) must be longer than your longest token lifetime signed by that key (access tokens default to 1 hour).
- Keys are stored by default under `{ContentRootPath}/keys` and encrypted with ASP.NET Core Data Protection (`DataProtectKeys = true`). Add `keys/` to `.gitignore`. For production or more than one instance, use a shared store (for example the EF operational store, since you already reference `Duende.IdentityServer.EntityFramework`) and shared Data Protection with `SetApplicationName(...)`.
- Since retired keys aren't deleted, the store grows by about one key every 30 days. Clean it up yourself if needed.
