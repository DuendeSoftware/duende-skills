# Hosting pattern & IssuerUri

## Recommendation: host IdentityServer separately
Co-hosting is technically possible (IdentityServer is just middleware), but a dedicated host is the recommended pattern:
- **Security isolation** – the token service holds signing keys and user credentials; a bug or dependency in the API shouldn't expose them.
- **Independent scaling/deploying** – auth changes rarely; APIs change often. Redeploying the API shouldn't log everyone out or rotate anything.
- **Authentication scheme conflicts** – an IdentityServer host uses cookie auth for its UI; an API uses JWT bearer. Mixing them requires careful default-scheme/policy configuration and is error-prone.
- **Multiple APIs/clients** later will all depend on it anyway.

If you still co-host (small project), add JWT bearer for the API with explicit schemes:
```csharp
builder.Services.AddIdentityServer()
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

builder.Services.AddAuthentication()
    .AddJwtBearer("api", o =>
    {
        o.Authority = "https://localhost:5001";
        o.TokenValidationParameters.ValidateAudience = false;
    });

builder.Services.AddAuthorization(o =>
    o.AddPolicy("api", p => p.AddAuthenticationSchemes("api").RequireAuthenticatedUser()
                             .RequireClaim("scope", "api1")));

var app = builder.Build();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapGet("/data", () => "secure").RequireAuthorization("api");
app.Run();
```
(Alternatively use `AddLocalApiAuthentication()` / `IdentityServerConstants.LocalApi.PolicyName` for local APIs.)

## IssuerUri: let it be inferred (usually)
By default the issuer is derived from the request host, which is correct when the public URL is consistent and forwarded headers are configured behind proxies. Set it explicitly only when you must have a fixed issuer regardless of how it's reached (e.g. internal vs external hostnames, containers calling via service name):
```csharp
builder.Services.AddIdentityServer(o => o.IssuerUri = "https://identity.mycompany.com");
```
Downside of hard-coding: it must match what clients/APIs expect exactly, and it breaks multi-host scenarios. Prefer fixing the proxy (`UseForwardedHeaders`) over setting IssuerUri.
