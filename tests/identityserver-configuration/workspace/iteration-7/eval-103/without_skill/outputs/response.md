# API Resources + API Scopes for audience claims

Scopes define *what* a client can do. API Resources group scopes and produce the `aud` claim. When a token is requested with a scope, every API resource that contains that scope is added to `aud`.

```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

var apiScopes = new[]
{
    // shared
    new ApiScope("manage", "Manage"),
    new ApiScope("enumerate", "Enumerate"),
    // invoice-specific
    new ApiScope("invoice.read", "Read invoices"),
    new ApiScope("invoice.pay", "Pay invoices"),
    // customer-specific
    new ApiScope("customer.read", "Read customers"),
    new ApiScope("customer.contact", "Contact customers")
};

var apiResources = new[]
{
    new ApiResource("invoice", "Invoice API")
    {
        Scopes = { "invoice.read", "invoice.pay", "manage", "enumerate" },
        ApiSecrets = { new Secret("invoice-introspection-secret".Sha256()) } // only if using reference tokens/introspection
    },
    new ApiResource("customer", "Customer API")
    {
        Scopes = { "customer.read", "customer.contact", "manage", "enumerate" }
    }
};

var clients = new[]
{
    new Client
    {
        ClientId = "backoffice",
        AllowedGrantTypes = GrantTypes.ClientCredentials,
        ClientSecrets = { new Secret(builder.Configuration["Clients:Backoffice:Secret"]!.Sha256()) },
        AllowedScopes = { "invoice.read", "customer.read", "manage", "enumerate" }
    }
};

builder.Services.AddIdentityServer(options =>
    {
        options.EmitStaticAudienceClaim = false;
    })
    .AddInMemoryApiScopes(apiScopes)
    .AddInMemoryApiResources(apiResources)
    .AddInMemoryClients(clients);

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

## Resulting audiences
| Requested scopes | `aud` |
|---|---|
| `invoice.read` | `invoice` |
| `customer.read` | `customer` |
| `manage` | `invoice`, `customer` |

Requesting a shared scope gives a token with both audiences. If you need strict isolation, either request API-specific scopes only, or use resource indicators (`resource=invoice` on the authorize/token request) and set `RequireResourceIndicator = true` on the ApiResource, so the token is limited to one audience.

## API side
```csharp
builder.Services.AddAuthentication("Bearer")
    .AddJwtBearer("Bearer", o =>
    {
        o.Authority = "https://identity.example.com";
        o.Audience = "invoice"; // "customer" in the Customer API
    });
```
Then check scopes with authorization policies (`RequireClaim("scope", "invoice.read")`).
