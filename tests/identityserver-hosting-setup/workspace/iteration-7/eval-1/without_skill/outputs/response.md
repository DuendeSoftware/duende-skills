# Minimal IdentityServer with in-memory stores

`Program.cs`:

```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer()
    .AddInMemoryApiScopes(new[]
    {
        new ApiScope("api1", "My API")
    })
    .AddInMemoryClients(new[]
    {
        new Client
        {
            ClientId = "m2m.client",
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            ClientSecrets = { new Secret("secret".Sha256()) },
            AllowedScopes = { "api1" }
        }
    });

var app = builder.Build();

app.UseRouting();
app.UseIdentityServer();   // also adds authentication middleware
app.UseAuthorization();

app.MapGet("/", () => "Hello World!");

app.Run();
```

Notes:
- `UseIdentityServer()` goes after `UseRouting()` and before `UseAuthorization()`; it calls `UseAuthentication()` internally so you don't need a separate call.
- The secret is hashed with `.Sha256()` – IdentityServer compares hashes.
- In-memory stores and the automatically generated signing key are fine for dev; use persistent stores/key management in production.
- Test: `POST /connect/token` with `grant_type=client_credentials&client_id=m2m.client&client_secret=secret&scope=api1`.
