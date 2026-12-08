# Validating DPoP proofs in your API

## Packages
```xml
<PackageReference Include="Microsoft.AspNetCore.Authentication.JwtBearer" Version="10.0.0" />
<PackageReference Include="Duende.AspNetCore.Authentication.JwtBearer" Version="*" />
```
`Duende.AspNetCore.Authentication.JwtBearer` adds DPoP proof validation on top of the standard JWT bearer handler.

## Program.cs (API)
```csharp
using Duende.AspNetCore.Authentication.JwtBearer.DPoP;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication("token")
    .AddJwtBearer("token", options =>
    {
        options.Authority = "https://identity.example.com";
        options.TokenValidationParameters.ValidateAudience = false; // or set Audience = "api1"
        options.MapInboundClaims = false;
        options.TokenValidationParameters.ValidTypes = ["at+jwt"];
    });

// Add DPoP validation to the "token" scheme
builder.Services.ConfigureDPoPTokensForScheme("token", dpop =>
{
    dpop.TokenMode = DPoPMode.DPoPOnly;          // reject plain Bearer tokens
    dpop.ProofTokenValidityDuration = TimeSpan.FromSeconds(60);
    dpop.ClientClockSkew = TimeSpan.FromMinutes(1);
});

// Replay detection uses IDistributedCache
builder.Services.AddDistributedMemoryCache(); // use Redis etc. in production

builder.Services.AddAuthorization();

var app = builder.Build();
app.UseAuthentication();
app.UseAuthorization();
app.MapGet("/data", () => "ok").RequireAuthorization();
app.Run();
```

## What gets checked
- `Authorization: DPoP <token>` scheme (not Bearer).
- The `DPoP` header proof: signature, `typ=dpop+jwt`, `htm`/`htu` match the request, `iat` freshness, `jti` not replayed, `ath` = hash of the access token.
- The proof key's thumbprint matches the access token's `cnf.jkt` claim.
- Failures return 401 with `WWW-Authenticate: DPoP error=...` (and a `DPoP-Nonce` if nonces are enabled).

Use `DPoPMode.DPoPAndBearer` during migration if some clients still send Bearer tokens.
