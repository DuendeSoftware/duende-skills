# API Resources + API Scopes for Invoice and Customer APIs

`ApiScope` = permission. `ApiResource` = a logical API; its **name becomes the `aud` claim** whenever any of its scopes is granted. Shared scopes (`manage`, `enumerate`) are listed in both resources.

## Program.cs

```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
{
    options.Events.RaiseErrorEvents = true;
    options.Events.RaiseInformationEvents = true;
    options.Events.RaiseFailureEvents = true;
    options.Events.RaiseSuccessEvents = true;
})
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryApiResources(Config.ApiResources)
    .AddInMemoryClients(Config.Clients);

var app = builder.Build();
app.UseIdentityServer();
app.UseAuthorization();
app.MapGet("/", () => "IdentityServer is running");
app.Run();

public static class Config
{
    public static IEnumerable<ApiScope> ApiScopes =>
        new List<ApiScope>
        {
            // Invoice-specific
            new ApiScope("invoice.read", "Reads your invoices."),
            new ApiScope("invoice.pay",  "Pays your invoices."),

            // Customer-specific
            new ApiScope("customer.read",    "Reads customer information."),
            new ApiScope("customer.contact", "Allows contacting customers."),

            // Shared
            new ApiScope("manage",    "Provides administrative access."),
            new ApiScope("enumerate", "Allows enumerating data.")
        };

    public static IEnumerable<ApiResource> ApiResources =>
        new List<ApiResource>
        {
            new ApiResource("invoice", "Invoice API")
            {
                Scopes = { "invoice.read", "invoice.pay", "manage", "enumerate" }
            },
            new ApiResource("customer", "Customer API")
            {
                Scopes = { "customer.read", "customer.contact", "manage", "enumerate" },
                UserClaims = { "department_id", "sales_region" } // optional
            }
        };

    public static IEnumerable<Client> Clients => new[]
    {
        new Client
        {
            ClientId = "invoice-worker",
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            ClientSecrets = { new Secret("<hash from config>") },
            AllowedScopes = { "invoice.read", "invoice.pay", "manage" }
        }
    };
}
```

## Resulting `aud` claims

| Requested scopes | `aud` |
|---|---|
| `invoice.read invoice.pay` | `"invoice"` |
| `customer.read` | `"customer"` |
| `invoice.read customer.read` | `["invoice", "customer"]` |
| `manage` (shared) | `["invoice", "customer"]` |

## Strict isolation for shared scopes (RFC 8707)

Because `manage`/`enumerate` belong to both resources, a token with them is valid at both APIs. To get a single-audience token, the client sends the `resource` parameter (resource indicators); set `RequireResourceIndicator = true` on a resource so its audience is only included when explicitly requested:

```csharp
new ApiResource("urn:invoice", "Invoice API")
{
    Scopes = { "invoice.read", "invoice.pay", "manage", "enumerate" },
    RequireResourceIndicator = true
}
```
(Resource isolation requires Standard/Advanced edition or higher.)

## API side

Each API validates its own audience:

```csharp
builder.Services.AddAuthentication("Bearer")
    .AddJwtBearer("Bearer", o =>
    {
        o.Authority = "https://identity.example.com";
        o.Audience = "invoice"; // "customer" in the Customer API
        o.TokenValidationParameters.ValidTypes = new[] { "at+jwt" };
    });
```
Then enforce scopes with authorization policies (`RequireClaim("scope", "invoice.pay")`).
