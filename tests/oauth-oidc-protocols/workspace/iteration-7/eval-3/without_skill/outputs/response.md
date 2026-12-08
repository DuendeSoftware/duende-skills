# Validating reference tokens with introspection

A reference token is an opaque handle, so the API can't validate it locally. It has to ask the token server through the introspection endpoint (RFC 7662). The API authenticates to that endpoint with its **API resource** name and an **ApiSecret**: `catalog-api` / `api-secret`.

## Manual call with IdentityModel
```csharp
using IdentityModel.Client;

var client = httpClientFactory.CreateClient();
var disco = await client.GetDiscoveryDocumentAsync("https://identity.example.com");
if (disco.IsError) throw new Exception(disco.Error);

var result = await client.IntrospectTokenAsync(new TokenIntrospectionRequest
{
    Address = disco.IntrospectionEndpoint,
    ClientId = "catalog-api",
    ClientSecret = "api-secret",
    Token = token
});

if (result.IsError) throw new Exception(result.Error);     // transport/auth error
if (!result.IsActive) return Results.Unauthorized();       // revoked/expired/unknown
var claims = result.Claims;                                // sub, scope, client_id, exp...
```

Raw protocol:
```
POST /connect/introspect
Authorization: Basic base64(catalog-api:api-secret)
Content-Type: application/x-www-form-urlencoded

token=<opaque token>
```
Response: `{"active": true, "sub": "...", "scope": "catalog.read", ...}` or `{"active": false}`.

## Recommended: authentication handler in Program.cs
Package: `Duende.AspNetCore.Authentication.OAuth2Introspection` (formerly `IdentityModel.AspNetCore.OAuth2Introspection`).
```csharp
builder.Services.AddAuthentication("token")
    .AddOAuth2Introspection("token", o =>
    {
        o.Authority = builder.Configuration["IdentityServer:Authority"];
        o.ClientId = "catalog-api";
        o.ClientSecret = "api-secret";
        o.EnableCaching = true;                     // requires IDistributedCache
        o.CacheDuration = TimeSpan.FromMinutes(5);
    });
builder.Services.AddDistributedMemoryCache();

builder.Services.AddAuthorization(o =>
    o.AddPolicy("catalog.read", p => p.RequireClaim("scope", "catalog.read")));

var app = builder.Build();
app.UseAuthentication();
app.UseAuthorization();
app.MapGet("/catalog", () => "items").RequireAuthorization("catalog.read");
app.Run();
```

## IdentityServer side
```csharp
new ApiResource("catalog-api")
{
    Scopes = { "catalog.read" },
    ApiSecrets = { new Secret("api-secret".Sha256()) }
}
```
The client must have `AccessTokenType = AccessTokenType.Reference`.

If your API accepts both JWTs and reference tokens, register both JwtBearer and introspection, and use a `ForwardDefaultSelector` to pick a handler based on whether the token contains a `.`. Caching cuts down on introspection calls, but a revoked token can stay valid for up to the cache duration.
