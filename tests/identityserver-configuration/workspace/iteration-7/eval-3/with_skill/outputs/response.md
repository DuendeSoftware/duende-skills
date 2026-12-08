# Audience isolation for `catalog-api` and `orders-api`

Plain `ApiScope`s produce **no `aud` claim**, so a token would work at any API. Use `ApiResource`s: the resource name becomes the token's `aud`, and each API validates its own audience.

Since both APIs need "read", give each its own scope names (recommended) so requesting one API's read never yields the other's audience.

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
    .AddInMemoryClients(Config.Clients(builder.Configuration));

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
            new ApiScope("catalog.read",  "Read the product catalog"),
            new ApiScope("catalog.write", "Modify the product catalog"),
            new ApiScope("orders.read",   "Read orders")
        };

    public static IEnumerable<ApiResource> ApiResources =>
        new[]
        {
            new ApiResource("catalog-api", "Catalog API")
            {
                Scopes = { "catalog.read", "catalog.write" }
            },
            new ApiResource("orders-api", "Orders API")
            {
                Scopes = { "orders.read" }
            }
        };

    public static IEnumerable<Client> Clients(IConfiguration cfg) => new[]
    {
        new Client
        {
            ClientId = "catalog-sync",
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            ClientSecrets = { new Secret(cfg["Clients:CatalogSync:SecretHash"]) },
            AllowedScopes = { "catalog.read", "catalog.write" }
        }
    };
}
```

Resulting tokens:

| Scopes requested | `aud` |
|---|---|
| `catalog.read catalog.write` | `catalog-api` |
| `orders.read` | `orders-api` |
| `catalog.read orders.read` | `["catalog-api", "orders-api"]` (client asked for both) |

## If you must keep a shared scope literally named `read`

```csharp
new ApiScope("read"), new ApiScope("write"),

new ApiResource("catalog-api") { Scopes = { "read", "write" }, RequireResourceIndicator = true },
new ApiResource("orders-api")  { Scopes = { "read" },          RequireResourceIndicator = true }
```

Without resource indicators, requesting `read` yields `aud: ["catalog-api", "orders-api"]` — no isolation. With `RequireResourceIndicator = true`, the client must send `resource=catalog-api` (RFC 8707) and gets a token whose audience is only that API. (Resource isolation requires Standard/Advanced edition or higher.)

## Each API validates its audience

```csharp
// catalog-api
builder.Services.AddAuthentication("Bearer")
    .AddJwtBearer("Bearer", o =>
    {
        o.Authority = "https://identity.example.com";
        o.Audience = "catalog-api";         // "orders-api" in the orders service
        o.TokenValidationParameters.ValidTypes = new[] { "at+jwt" };
    });

builder.Services.AddAuthorization(o =>
{
    o.AddPolicy("catalog.write", p => p.RequireClaim("scope", "catalog.write"));
});
```

A token for `catalog-api` is rejected by `orders-api` because its `aud` doesn't match.
