# Adding Dynamic Client Registration (DCR)

> Requires a **Standard** (or legacy Business/Enterprise with a new-format key), Advanced or Custom edition license. Community Edition does not include DCR. The same license key covers IdentityServer and the Configuration API.

## 1. NuGet package

```bash
dotnet add package Duende.IdentityServer.Configuration
dotnet add package Microsoft.AspNetCore.Authentication.JwtBearer
```

```xml
<ItemGroup>
  <PackageReference Include="Duende.IdentityServer" Version="8.0.0" />
  <PackageReference Include="Duende.IdentityServer.Configuration" Version="8.0.0" />
  <PackageReference Include="Microsoft.AspNetCore.Authentication.JwtBearer" Version="10.0.0" />
  <PackageReference Include="Serilog.AspNetCore" Version="8.0.3" />
</ItemGroup>
```

## 2. Program.cs

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;
using Serilog;

var builder = WebApplication.CreateBuilder(args);

builder.Host.UseSerilog((ctx, lc) => lc
    .WriteTo.Console()
    .ReadFrom.Configuration(ctx.Configuration));

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(/* unchanged */)
    .AddInMemoryApiScopes(/* unchanged, includes "IdentityServer.Configuration" */)
    .AddInMemoryClients(/* unchanged, includes "dcr.manager" */);

// DCR services
builder.Services.AddIdentityServerConfiguration();
// Production: persist DCR clients (Duende.IdentityServer.Configuration.EntityFramework)
//   .AddClientConfigurationStore();

// Secure the DCR endpoint
builder.Services.AddAuthentication()
    .AddJwtBearer("dcr", options =>
    {
        options.Authority = builder.Configuration["IdentityServer:IssuerUri"]; // https://identity.example.com
        options.Audience = "IdentityServer.Configuration";
        options.TokenValidationParameters.ValidTypes = ["at+jwt"];
        options.MapInboundClaims = false;
    });

builder.Services.AddAuthorization(options =>
{
    options.AddPolicy("dcr", policy =>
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
app.UseIdentityServer();   // also runs authentication
app.UseAuthorization();

app.MapRazorPages();

// Maps POST /connect/dcr
app.MapDynamicClientRegistration()
    .RequireAuthorization("dcr");

app.Run();
```

Note: for the API resource audience `IdentityServer.Configuration` to appear in the token, add an `ApiResource("IdentityServer.Configuration") { Scopes = { "IdentityServer.Configuration" } }` (via `AddInMemoryApiResources`), or drop the audience check and rely on the scope policy (`options.TokenValidationParameters.ValidateAudience = false`).

## 3. Test

```http
# 1. Get a token with dcr.manager / client_credentials, scope=IdentityServer.Configuration
POST /connect/token
grant_type=client_credentials&client_id=dcr.manager&client_secret=dcr-secret&scope=IdentityServer.Configuration

# 2. Register
POST /connect/dcr
Authorization: Bearer <token>
Content-Type: application/json

{
  "client_name": "My Dynamic App",
  "redirect_uris": ["https://app.example.com/callback"],
  "grant_types": ["authorization_code"],
  "response_types": ["code"],
  "token_endpoint_auth_method": "client_secret_basic"
}
```

Response (RFC 7591) contains `client_id`, `client_secret`, echoed metadata, etc.

## Key points
- `AddIdentityServerConfiguration()` registers services; `MapDynamicClientRegistration()` maps `/connect/dcr` — both required.
- Never expose `/connect/dcr` without an authorization policy.
- In-memory clients are fine for static config, but use a persistent `IClientConfigurationStore` (EF) for dynamically registered clients in production.
- Consider a custom `DynamicClientRegistrationValidator` to restrict grant types and require PKCE.
