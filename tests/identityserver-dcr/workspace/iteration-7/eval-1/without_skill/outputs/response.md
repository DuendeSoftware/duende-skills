# Adding Dynamic Client Registration (DCR) to Duende IdentityServer

DCR ships in a separate package, `Duende.IdentityServer.Configuration`. It adds the `/connect/dcr` endpoint (RFC 7591).

## 1. NuGet package

```xml
<ItemGroup>
  <PackageReference Include="Duende.IdentityServer" Version="8.0.0" />
  <PackageReference Include="Duende.IdentityServer.Configuration" Version="8.0.0" />
  <PackageReference Include="Microsoft.AspNetCore.Authentication.JwtBearer" Version="10.0.0" />
  <PackageReference Include="Serilog.AspNetCore" Version="8.0.3" />
</ItemGroup>
```

Keep the Configuration package version the same as `Duende.IdentityServer`.

## 2. Program.cs

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Configuration;
using Duende.IdentityServer.Models;
using Serilog;

var builder = WebApplication.CreateBuilder(args);

builder.Host.UseSerilog((ctx, lc) => lc
    .WriteTo.Console()
    .ReadFrom.Configuration(ctx.Configuration));

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(/* ...as before... */)
    .AddInMemoryApiScopes(/* ...as before... */)
    .AddInMemoryClients(/* ...as before... */);

// DCR services
builder.Services.AddIdentityServerConfiguration(opt =>
{
    // optional: options for DCR (e.g., secret lifetime)
    // opt.DynamicClientRegistration.SecretLifetime = TimeSpan.FromDays(90);
})
// A store is required to persist registered clients.
// In-memory is for development only; use the EF store in production.
.AddInMemoryClientConfigurationStore();

// Protect the DCR endpoint with access tokens from this IdentityServer
builder.Services.AddAuthentication()
    .AddJwtBearer("dcr", options =>
    {
        options.Authority = builder.Configuration["IdentityServer:IssuerUri"]; // https://identity.example.com
        options.MapInboundClaims = false;
        options.TokenValidationParameters.ValidateAudience = false;
    });

builder.Services.AddAuthorization(options =>
{
    options.AddPolicy("DCR", policy =>
    {
        policy.AddAuthenticationSchemes("dcr");
        policy.RequireAuthenticatedUser();
        policy.RequireClaim("scope", "IdentityServer.Configuration");
    });
});

builder.Services.AddRazorPages();

var app = builder.Build();

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();

app.MapRazorPages();

// Map /connect/dcr and require the policy
app.MapDynamicClientRegistration().RequireAuthorization("DCR");

app.Run();
```

Notes:
- `AddInMemoryClientConfigurationStore()` only works together with `AddInMemoryClients` for demos; for real use, use `Duende.IdentityServer.Configuration.EntityFramework` with `.AddClientConfigurationStore()` and the EF configuration store on IdentityServer.
- The `dcr.manager` client you already have (client credentials, scope `IdentityServer.Configuration`) can obtain a token and call the endpoint.

## 3. Calling it

```http
POST https://identity.example.com/connect/dcr
Authorization: Bearer <token for dcr.manager>
Content-Type: application/json

{
  "client_name": "My App",
  "grant_types": ["authorization_code"],
  "redirect_uris": ["https://myapp.example.com/signin-oidc"],
  "scope": "openid profile api1"
}
```

The response contains `client_id`, `client_secret` and the registered metadata.

**Important:** Never map the endpoint without `RequireAuthorization` in production — otherwise anyone can register clients.
