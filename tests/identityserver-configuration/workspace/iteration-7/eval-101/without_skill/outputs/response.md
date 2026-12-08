# Machine-to-machine client `billing-service`

## appsettings.json
```json
{
  "Logging": { "LogLevel": { "Default": "Information", "Microsoft.AspNetCore": "Warning" } },
  "AllowedHosts": "*",
  "Clients": {
    "BillingService": {
      "Secret": ""
    }
  }
}
```
Don't commit the real value. Use user-secrets in development (`dotnet user-secrets set "Clients:BillingService:Secret" "<value>"`) and an environment variable (`Clients__BillingService__Secret`) or Key Vault in production.

## Program.cs
```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

var billingSecret = builder.Configuration["Clients:BillingService:Secret"];
if (string.IsNullOrWhiteSpace(billingSecret))
    throw new InvalidOperationException("Clients:BillingService:Secret is not configured.");

var apiScopes = new[]
{
    new ApiScope("invoices.read", "Read invoices"),
    new ApiScope("invoices.pay", "Pay invoices")
};

var clients = new[]
{
    new Client
    {
        ClientId = "billing-service",
        ClientName = "Billing Service",
        AllowedGrantTypes = GrantTypes.ClientCredentials,
        ClientSecrets = { new Secret(billingSecret.Sha256()) },
        AllowedScopes = { "invoices.read", "invoices.pay" },
        AccessTokenLifetime = 3600
    }
};

builder.Services.AddIdentityServer()
    .AddInMemoryApiScopes(apiScopes)
    .AddInMemoryClients(clients);

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

- `GrantTypes.ClientCredentials`: no user is involved, so there are no identity scopes or refresh tokens.
- The secret is hashed with `.Sha256()`. IdentityServer compares hashes.
- If possible, use `private_key_jwt` or mTLS instead of shared secrets for stronger client authentication.
