# Audience isolation for `catalog-api` and `orders-api`

If both APIs share a scope literally named `read`, then any token with `read` would get **both** audiences. That breaks isolation. Give each API its own scope names:

```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

var apiScopes = new[]
{
    new ApiScope("catalog.read", "Read the catalog"),
    new ApiScope("catalog.write", "Write the catalog"),
    new ApiScope("orders.read", "Read orders")
};

var apiResources = new[]
{
    new ApiResource("catalog-api", "Catalog API")
    {
        Scopes = { "catalog.read", "catalog.write" },
        RequireResourceIndicator = true
    },
    new ApiResource("orders-api", "Orders API")
    {
        Scopes = { "orders.read" },
        RequireResourceIndicator = true
    }
};

var clients = new[]
{
    new Client
    {
        ClientId = "worker",
        AllowedGrantTypes = GrantTypes.ClientCredentials,
        ClientSecrets = { new Secret(builder.Configuration["Clients:Worker:Secret"]!.Sha256()) },
        AllowedScopes = { "catalog.read", "catalog.write", "orders.read" }
    }
};

builder.Services.AddIdentityServer()
    .AddInMemoryApiScopes(apiScopes)
    .AddInMemoryApiResources(apiResources)
    .AddInMemoryClients(clients);

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

## Why it works
- An API resource adds its name to `aud` when one of its scopes is requested. `catalog.*` gives `aud=catalog-api`, and `orders.read` gives `aud=orders-api`.
- `RequireResourceIndicator = true` means the audience is only included when the client explicitly asks for it with `resource=catalog-api` (RFC 8707). Even if a client requests scopes for both APIs in one go, each token is scoped to a single audience. With refresh tokens, a client can then get a separate access token per resource.

Token request example:
```
POST /connect/token
grant_type=client_credentials&scope=catalog.read catalog.write&resource=catalog-api
```

## API validation
```csharp
// catalog-api
.AddJwtBearer(o => { o.Authority = "https://id.example.com"; o.Audience = "catalog-api"; });
// orders-api
.AddJwtBearer(o => { o.Authority = "https://id.example.com"; o.Audience = "orders-api"; });
```
A catalog token is rejected by orders-api because of the `aud` mismatch. Also check the specific scope in authorization policies.

If you really must keep the scope name `read` shared, you can't isolate by scope alone. Rely on resource indicators: `RequireResourceIndicator = true` on both resources, with clients always sending `resource=`.
