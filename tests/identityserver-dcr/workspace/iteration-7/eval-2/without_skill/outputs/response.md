# Securing /connect/dcr with JWT bearer + scope check

By default, `MapDynamicClientRegistration()` returns an endpoint convention builder. Attach an authorization policy that requires a JWT bearer token carrying the `IdentityServer.Configuration` scope.

## Package

```xml
<PackageReference Include="Duende.IdentityServer.Configuration" Version="8.0.0" />
<PackageReference Include="Microsoft.AspNetCore.Authentication.JwtBearer" Version="10.0.0" />
```

## Program.cs

```csharp
builder.Services.AddIdentityServer()
    /* ... existing resources/scopes/clients ... */;

builder.Services.AddIdentityServerConfiguration()
    .AddInMemoryClientConfigurationStore(); // EF store in production

builder.Services.AddAuthentication()
    .AddJwtBearer("dcr-token", options =>
    {
        options.Authority = "https://identity.example.com";
        options.MapInboundClaims = false; // keep "scope" claim name as-is
        // Scope-only (no ApiResource) tokens have no specific audience by default
        options.TokenValidationParameters.ValidateAudience = false;
        options.TokenValidationParameters.ValidTypes = new[] { "at+jwt" };
    });

builder.Services.AddAuthorization(options =>
{
    options.AddPolicy("dcr", policy =>
    {
        policy.AddAuthenticationSchemes("dcr-token");
        policy.RequireAuthenticatedUser();
        policy.RequireClaim("scope", "IdentityServer.Configuration");
    });
});

var app = builder.Build();

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();

app.MapRazorPages();
app.MapDynamicClientRegistration().RequireAuthorization("dcr");

app.Run();
```

Key points:
- Use a **named scheme** and `AddAuthenticationSchemes` on the policy so you don't change IdentityServer's default cookie scheme.
- `MapInboundClaims = false` ensures the claim type is `scope` (otherwise it gets mapped to the long Microsoft URI).
- Better: define an `ApiResource("IdentityServer.Configuration") { Scopes = { "IdentityServer.Configuration" } }` and validate audience (`options.Audience = "IdentityServer.Configuration"`) instead of disabling audience validation.
- Only the `dcr.manager` client is allowed the scope, so only it can obtain a token to register clients.

## Test

```bash
TOKEN=$(curl -s -d "grant_type=client_credentials&client_id=dcr.manager&client_secret=dcr-secret&scope=IdentityServer.Configuration" \
  https://identity.example.com/connect/token | jq -r .access_token)

curl -X POST https://identity.example.com/connect/dcr \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"client_name":"x","grant_types":["client_credentials"],"scope":"api1"}'
```

Without a token → 401; token without the scope → 403.
