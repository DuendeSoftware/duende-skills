# Securing `/connect/dcr` with JWT bearer + scope check

Add `Microsoft.AspNetCore.Authentication.JwtBearer` and `Duende.IdentityServer.Configuration`.

```csharp
builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(/* ... */)
    .AddInMemoryApiScopes(/* includes "IdentityServer.Configuration" */)
    .AddInMemoryApiResources(new[]
    {
        new ApiResource("IdentityServer.Configuration")
        {
            Scopes = { "IdentityServer.Configuration" }
        }
    })
    .AddInMemoryClients(/* includes dcr.manager with scope IdentityServer.Configuration */);

builder.Services.AddIdentityServerConfiguration();

// JWT bearer scheme dedicated to DCR
builder.Services.AddAuthentication()
    .AddJwtBearer("dcr", options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "IdentityServer.Configuration";
        options.TokenValidationParameters.ValidTypes = ["at+jwt"]; // reject id_tokens etc.
        options.MapInboundClaims = false;
    });

// Policy: authenticated via "dcr" scheme AND has the scope
builder.Services.AddAuthorization(options =>
{
    options.AddPolicy("dcr", policy =>
    {
        policy.AddAuthenticationSchemes("dcr");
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

app.MapDynamicClientRegistration()
    .RequireAuthorization("dcr");

app.Run();
```

## How it works
- The `dcr.manager` client (client credentials) requests a token with scope `IdentityServer.Configuration`.
- The token's `aud` is `IdentityServer.Configuration` (from the ApiResource), `typ` is `at+jwt`, and it contains `scope: IdentityServer.Configuration`.
- `RequireAuthorization("dcr")` returns 401 with no/invalid token and 403 if the scope is missing.
- `AddAuthenticationSchemes("dcr")` ensures the bearer scheme is used rather than IdentityServer's cookie scheme.

```bash
TOKEN=$(curl -s -d "grant_type=client_credentials&client_id=dcr.manager&client_secret=dcr-secret&scope=IdentityServer.Configuration" https://identity.example.com/connect/token | jq -r .access_token)
curl -X POST https://identity.example.com/connect/dcr -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"client_name":"App","redirect_uris":["https://app.example.com/cb"],"grant_types":["authorization_code"]}'
```

## Hardening tips
- Never leave `/connect/dcr` anonymous.
- Use a strong secret (or private_key_jwt) for `dcr.manager`, not `"dcr-secret"`.
- Combine with a custom `DynamicClientRegistrationValidator` (restrict grant types, enforce PKCE/HTTPS) and you can use `context.Caller` to apply per-caller rules.
- Persist DCR clients with `AddClientConfigurationStore()` in production.
