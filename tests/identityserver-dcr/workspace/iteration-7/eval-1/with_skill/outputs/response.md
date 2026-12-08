# Adding Dynamic Client Registration (DCR)

DCR needs the separate `Duende.IdentityServer.Configuration` package and a **Standard edition or higher** license (Business/Enterprise legacy with a new-format key, Standard, Advanced, Custom). Community Edition does not include DCR. The same license key covers IdentityServer and the Configuration API.

## 1. NuGet package

```bash
dotnet add package Duende.IdentityServer.Configuration
```

```xml
<ItemGroup>
  <PackageReference Include="Duende.IdentityServer" Version="8.0.0" />
  <PackageReference Include="Duende.IdentityServer.Configuration" Version="8.0.0" />
  <PackageReference Include="Duende.IdentityServer.Configuration.EntityFramework" Version="8.0.0" />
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

builder.Host.UseSerilog((ctx, lc) => lc.WriteTo.Console().ReadFrom.Configuration(ctx.Configuration));

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(/* ...unchanged... */)
    .AddInMemoryApiScopes(/* ...includes "IdentityServer.Configuration"... */)
    .AddInMemoryClients(/* ...unchanged, includes dcr.manager... */);

// Registers the DCR services (validator, request processor, response generator)
builder.Services.AddIdentityServerConfiguration();
// For production, persist registered clients (requires the EF package + a configured ConfigurationDbContext):
//   builder.Services.AddIdentityServerConfiguration().AddClientConfigurationStore();

// Secure the DCR endpoint: JWT bearer + scope check
builder.Services.AddAuthentication()
    .AddJwtBearer("dcr", options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "IdentityServer.Configuration";
        options.TokenValidationParameters.ValidTypes = ["at+jwt"];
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
app.UseIdentityServer();
app.UseAuthorization();

app.MapRazorPages();

// Maps POST /connect/dcr
app.MapDynamicClientRegistration()
    .RequireAuthorization("dcr");

app.Run();
```

`AddIdentityServerConfiguration()` registers services; `MapDynamicClientRegistration()` (from `Duende.IdentityServer.Configuration`) maps `/connect/dcr`. Both are required. Never leave the endpoint unauthenticated.

For the API resource audience: add an `ApiResource("IdentityServer.Configuration") { Scopes = { "IdentityServer.Configuration" } }` so tokens carry the audience.

## 3. Calling it

`dcr.manager` gets a token via client credentials with scope `IdentityServer.Configuration`, then:

```http
POST /connect/dcr
Authorization: Bearer <token>
Content-Type: application/json

{ "client_name": "My Dynamic App", "redirect_uris": ["https://app.example.com/callback"],
  "grant_types": ["authorization_code"], "response_types": ["code"] }
```

Response: `client_id`, generated `client_secret`, echoed metadata.

## Notes
- In-memory clients are lost on restart; use `AddClientConfigurationStore()` (EF) or a custom `IClientConfigurationStore` in production.
- Customize validation by subclassing `DynamicClientRegistrationValidator` (restrict grant types, enforce PKCE, HTTPS redirect URIs).
