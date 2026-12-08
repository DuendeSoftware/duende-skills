# Minimal IdentityServer with in-memory stores

`Config.cs`:
```csharp
using Duende.IdentityServer.Models;

public static class Config
{
    public static IEnumerable<ApiScope> ApiScopes =>
        [ new ApiScope("api1", "My API") ];

    public static IEnumerable<Client> Clients =>
        [
            new Client
            {
                ClientId = "m2m.client",
                AllowedGrantTypes = GrantTypes.ClientCredentials,
                ClientSecrets = { new Secret("secret".Sha256()) },
                AllowedScopes = { "api1" }
            }
        ];
}
```

`Program.cs`:
```csharp
var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer()   // also calls AddAuthentication
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

var app = builder.Build();

app.UseStaticFiles();
app.UseRouting();          // 1. routing first
app.UseIdentityServer();   // 2. includes UseAuthentication – don't add it again
app.UseAuthorization();    // 3. always after UseIdentityServer

app.MapGet("/", () => "Hello World!");

app.Run();
```

Notes:
- Secrets are stored hashed (`.Sha256()`); the client sends plain `secret`.
- In-memory stores are for dev/demo; use EF or Duende Storage in production.
- Add a license key via configuration (`options.LicenseKey = builder.Configuration["IdentityServer:LicenseKey"]`) for production.
- Exclude the `keys/` folder created by automatic key management from source control.

Test: `POST /connect/token` with `grant_type=client_credentials&client_id=m2m.client&client_secret=secret&scope=api1`.
