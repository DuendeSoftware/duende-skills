# Validating Reference Tokens via Introspection

A reference token is an opaque handle. It has no signature and no claims you could check yourself. The actual token data stays in IdentityServer's persisted grant store. To validate it, the API calls the **introspection endpoint** (RFC 7662) and **authenticates as itself**, using its API resource name and the API secret. IdentityServer answers with `active: true/false` and the claims.

## Server side (IdentityServer)
The API must be an `ApiResource` with a secret. The client must issue reference tokens:
```csharp
new ApiResource("catalog-api")
{
    Scopes = { "catalog.read" },
    ApiSecrets = { new Secret("api-secret".Sha256()) }
};

new Client
{
    ClientId = "some.client",
    AccessTokenType = AccessTokenType.Reference,
    // ...
};
```

## Protocol
```
POST /connect/introspect        (URL taken from discovery: introspection_endpoint)
Authorization: Basic base64(catalog-api:api-secret)
Content-Type: application/x-www-form-urlencoded

token=<reference_token>&token_type_hint=access_token
```
Active response:
```json
{ "active": true, "iss": "https://identity.example.com", "client_id": "some.client",
  "sub": "818727", "scope": "catalog.read", "exp": 1735689600, "aud": "catalog-api" }
```
Inactive response (expired, revoked or unknown): `{ "active": false }`. Treat this as **401**.

## Option A: Manual call with IdentityModel
```csharp
using IdentityModel.Client;

var http = new HttpClient();

var disco = await http.GetDiscoveryDocumentAsync("https://identity.example.com");
if (disco.IsError) throw new Exception(disco.Error);

var result = await http.IntrospectTokenAsync(new TokenIntrospectionRequest
{
    Address = disco.IntrospectionEndpoint,   // never hardcode
    ClientId = "catalog-api",
    ClientSecret = "api-secret",
    Token = referenceToken,
    TokenTypeHint = "access_token"
});

if (result.IsError)
    throw new Exception(result.Error);          // transport / auth failure (e.g. wrong API secret -> 401)

if (!result.IsActive)
    return Results.Unauthorized();              // invalid, expired or revoked

var claims = result.Claims;                     // sub, client_id, scope, ...
```

## Option B (recommended): the introspection authentication handler
Rather than writing this by hand, use `Duende.AspNetCore.Authentication.OAuth2Introspection`. It uses discovery, caches results, and builds the `ClaimsPrincipal` for you:

```xml
<PackageReference Include="Duende.AspNetCore.Authentication.OAuth2Introspection" Version="7.*" />
```

```csharp
var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication("token")
    .AddOAuth2Introspection("token", options =>
    {
        options.Authority = builder.Configuration["IdentityServer:Authority"]; // https://identity.example.com
        options.ClientId = "catalog-api";
        options.ClientSecret = builder.Configuration["CatalogApi:Secret"];    // "api-secret" from user-secrets/vault
        options.EnableCaching = true;
        options.CacheDuration = TimeSpan.FromMinutes(1);
    });

builder.Services.AddDistributedMemoryCache(); // needed for caching

builder.Services.AddAuthorization(o =>
    o.AddPolicy("catalog.read", p => p.RequireAuthenticatedUser().RequireClaim("scope", "catalog.read")));

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", () => "Hello World!");
app.MapGet("/items", (HttpContext ctx) => new { sub = ctx.User.FindFirst("sub")?.Value })
   .RequireAuthorization("catalog.read");

app.Run();
```

### Supporting both JWTs and reference tokens
If some clients send JWTs and others send reference tokens, register both handlers. Then forward the request by token shape: a token containing dots is a JWT, anything else is a reference token.
```csharp
builder.Services.AddAuthentication("token")
    .AddJwtBearer("token", o =>
    {
        o.Authority = "https://identity.example.com";
        o.Audience = "catalog-api";
        o.ForwardDefaultSelector = Selector.ForwardReferenceToken("introspection");
    })
    .AddOAuth2Introspection("introspection", o =>
    {
        o.Authority = "https://identity.example.com";
        o.ClientId = "catalog-api";
        o.ClientSecret = "api-secret";
    });
```

## Notes
- **Credentials:** use the **API resource** name and secret, not a client's credentials.
- **Revocation:** the benefit of reference tokens is that revocation (`/connect/revocation`) takes effect immediately, so keep the cache duration short.
- **Cost:** each uncached request is a call to IdentityServer, so cache results and keep the HttpClient warm.
- **Secret storage:** don't store the secret in `appsettings.json`.
