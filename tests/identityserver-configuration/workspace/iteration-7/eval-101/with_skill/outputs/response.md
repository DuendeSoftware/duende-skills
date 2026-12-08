# `billing-service` machine-to-machine client

A backend service with no user → **client credentials** grant, confidential client, least-privilege scopes.

## appsettings.json

Store only the **SHA-256 hash (Base64)** of the secret, and supply it from user-secrets / environment variables / Key Vault in real deployments — never commit it.

```json
{
  "Logging": { "LogLevel": { "Default": "Information", "Microsoft.AspNetCore": "Warning" } },
  "AllowedHosts": "*",
  "Clients": {
    "BillingService": {
      "SecretHash": "<Base64 SHA-256 hash of the secret - supply via env var / Key Vault>"
    }
  }
}
```

(e.g. env var `Clients__BillingService__SecretHash`.)

## Program.cs

```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

var billingSecretHash = builder.Configuration["Clients:BillingService:SecretHash"]
    ?? throw new InvalidOperationException("Missing Clients:BillingService:SecretHash");

builder.Services.AddIdentityServer(options =>
{
    options.Events.RaiseErrorEvents = true;
    options.Events.RaiseInformationEvents = true;
    options.Events.RaiseFailureEvents = true;
    options.Events.RaiseSuccessEvents = true;
})
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients(billingSecretHash));

var app = builder.Build();

app.UseIdentityServer();
app.UseAuthorization();

app.MapGet("/", () => "IdentityServer is running");

app.Run();

public static class Config
{
    public static IEnumerable<ApiScope> ApiScopes =>
        new[]
        {
            new ApiScope("invoices.read", "Read invoices"),
            new ApiScope("invoices.pay",  "Pay invoices")
        };

    public static IEnumerable<Client> Clients(string billingSecretHash) =>
        new[]
        {
            new Client
            {
                ClientId = "billing-service",
                ClientName = "Billing Service (payment processing)",

                AllowedGrantTypes = GrantTypes.ClientCredentials,

                // Hash loaded from configuration - NOT hardcoded, NOT .Sha256() on a literal
                ClientSecrets = { new Secret(billingSecretHash) },

                AllowedScopes = { "invoices.read", "invoices.pay" }
            }
        };
}
```

If you'd rather keep the plaintext in a vault and hash at startup: `new Secret(builder.Configuration["Clients:BillingService:Secret"].Sha256())`.

## Notes

- No `openid`/identity resources: client credentials has no user, so only API scopes.
- `RequireClientSecret` defaults to `true` – correct for a confidential backend.
- Consider an `ApiResource("billing-api") { Scopes = { "invoices.read", "invoices.pay" } }` if the API should validate an `aud` claim.
- For a payment system, strongly consider asymmetric client auth (`private_key_jwt` with `AddJwtBearerClientAuthentication()`, or mTLS) instead of a shared secret.
- Multiple secrets can be added to `ClientSecrets` for zero-downtime rotation.
