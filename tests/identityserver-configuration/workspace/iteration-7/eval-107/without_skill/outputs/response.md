# Zero-downtime secret rotation for `payment-gateway`

IdentityServer accepts **any** of a client's non-expired secrets. You can add a second secret, move the client to it, then remove the old one.

```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

var cfg = builder.Configuration.GetSection("Clients:PaymentGateway");

var clients = new[]
{
    new Client
    {
        ClientId = "payment-gateway",
        AllowedGrantTypes = GrantTypes.ClientCredentials,
        AllowedScopes = { "payments" },
        ClientSecrets =
        {
            // old secret – valid until the transition ends
            new Secret(cfg["OldSecret"]!.Sha256())
            {
                Description = "Secret v1 (retiring)",
                Expiration = new DateTime(2027, 1, 15, 0, 0, 0, DateTimeKind.Utc)
            },
            // new secret
            new Secret(cfg["NewSecret"]!.Sha256())
            {
                Description = "Secret v2",
                Expiration = new DateTime(2027, 12, 31, 0, 0, 0, DateTimeKind.Utc)
            }
        }
    }
};

builder.Services.AddIdentityServer()
    .AddInMemoryApiScopes(new[] { new ApiScope("payments") })
    .AddInMemoryClients(clients);

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

## Rollover process
1. **Generate** a new strong random secret (e.g. 32+ bytes) and store it in your secret store.
2. **Add** it to the client alongside the old one, and deploy IdentityServer (or update the DB row for the EF store). Both secrets now work.
3. **Switch** the payment-gateway service to the new secret and deploy it. Tokens already issued stay valid until they expire. Secrets only matter at the token endpoint.
4. **Verify** in logs and events (`TokenIssuedSuccessEvent`, client auth failures) that nothing still uses the old secret.
5. **Remove** the old secret, or let its `Expiration` end it automatically as a safety net.

Notes:
- Expired secrets are ignored automatically.
- With the EF Core configuration store, add a row to `ClientSecrets`. If client caching is on, the change applies when the cache expires.
- Consider moving to `private_key_jwt`: rotating public keys is the same process, and there is no shared secret to leak.
