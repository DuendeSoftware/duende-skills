# Accepting both JWT and reference (opaque) tokens

Use JWT Bearer for JWTs and OAuth 2.0 token introspection for reference tokens, and pick the handler per request with a forward selector.

Add the package:

```xml
<PackageReference Include="Duende.AspNetCore.Authentication.OAuth2Introspection" Version="7.*" />
```
(formerly `IdentityModel.AspNetCore.OAuth2Introspection`)

```csharp
using Microsoft.AspNetCore.Authentication.JwtBearer;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication("token")
    // JWT access tokens
    .AddJwtBearer("token", options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "catalog-api";
        options.MapInboundClaims = false;
        options.TokenValidationParameters.ValidTypes = new[] { "at+jwt" };
        options.TokenValidationParameters.NameClaimType = "name";
        options.TokenValidationParameters.RoleClaimType = "role";

        // if token does not contain a dot, it is a reference token -> introspection
        options.ForwardDefaultSelector = context =>
        {
            var header = context.Request.Headers.Authorization.ToString();
            if (header.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase))
            {
                var token = header["Bearer ".Length..].Trim();
                if (!token.Contains('.')) return "introspection";
            }
            return null;
        };
    })
    // reference tokens
    .AddOAuth2Introspection("introspection", options =>
    {
        options.Authority = "https://identity.example.com";
        options.ClientId = "catalog-api";      // ApiResource name
        options.ClientSecret = "api-secret";   // ApiResource secret
        options.NameClaimType = "name";
        options.RoleClaimType = "role";
        options.EnableCaching = true;
        options.CacheDuration = TimeSpan.FromMinutes(5);
    });

builder.Services.AddDistributedMemoryCache(); // needed for introspection caching

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseHttpsRedirection();
app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", () => "Hello World!").RequireAuthorization();

app.Run();
```

Notes:
- IdentityServer side: the `ApiResource("catalog-api")` needs `ApiSecrets = { new Secret("api-secret".Sha256()) }` so it can call the introspection endpoint; clients that should get reference tokens use `AccessTokenType = AccessTokenType.Reference`.
- Introspection adds a network call per token, so caching is recommended (it's keyed on a hash of the token).
- Keep the secret out of source in production.
