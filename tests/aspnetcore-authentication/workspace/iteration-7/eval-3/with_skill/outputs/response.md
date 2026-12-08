# Accepting both JWT and reference tokens

The approach is to use the JWT Bearer handler as the main scheme. It forwards opaque (reference) tokens to an OAuth 2.0 introspection handler.

## Packages

```xml
<PackageReference Include="Duende.AspNetCore.Authentication.OAuth2Introspection" Version="*" />
<PackageReference Include="Duende.AspNetCore.Authentication.JwtBearer" Version="*" />
```

`Selector.ForwardReferenceToken` is a small helper. It checks whether the bearer token contains a `.`: a JWT does, a reference token doesn't.

## Program.cs

```csharp
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication("Bearer")
    .AddJwtBearer("Bearer", options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "catalog-api";
        options.MapInboundClaims = false;

        options.TokenValidationParameters = new TokenValidationParameters
        {
            ValidateAudience = true,
            ValidAudience = "catalog-api",
            ValidTypes = new[] { "at+jwt" },
            NameClaimType = "name",
            RoleClaimType = "role"
        };

        // Tokens without a "." (reference tokens) go to the introspection scheme
        options.ForwardDefaultSelector = Selector.ForwardReferenceToken("introspection");
    })
    .AddOAuth2Introspection("introspection", options =>
    {
        options.Authority = "https://identity.example.com";
        options.ClientId = "catalog-api";     // ApiResource name
        options.ClientSecret = "api-secret";  // ApiResource secret

        options.NameClaimType = "name";
        options.RoleClaimType = "role";

        // Cache results so introspection isn't called on every request
        options.EnableCaching = true;
        options.CacheDuration = TimeSpan.FromMinutes(5);
    });

builder.Services.AddDistributedMemoryCache(); // needed when EnableCaching = true

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", () => "Hello World!").RequireAuthorization();

app.Run();
```

If your package version has no `Selector` helper, you can write the selector inline:

```csharp
options.ForwardDefaultSelector = ctx =>
{
    var auth = ctx.Request.Headers.Authorization.ToString();
    if (auth.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase))
    {
        var token = auth["Bearer ".Length..].Trim();
        if (!token.Contains('.')) return "introspection";
    }
    return null;
};
```

## IdentityServer configuration

The API needs a secret on its ApiResource so it can call the introspection endpoint:

```csharp
new ApiResource("catalog-api")
{
    Scopes = { "catalog" },
    ApiSecrets = { new Secret("api-secret".Sha256()) }
}
```

Clients that should get reference tokens use `AccessTokenType = AccessTokenType.Reference`.

## Notes
- **Validation paths:** JWTs are checked locally against the discovery keys, with no network call. Reference tokens are checked at `/connect/introspect`.
- **Secret storage:** keep `api-secret` in user-secrets or a key vault, not in code.
- **Middleware order:** `UseAuthentication` must run before `UseAuthorization`.
