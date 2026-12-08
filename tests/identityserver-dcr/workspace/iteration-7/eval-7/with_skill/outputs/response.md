# Hosting DCR in a separate application

Architecture:
- **IdentityServer** (`https://identity.example.com`): issues tokens, reads clients from a shared database.
- **DCR host** (e.g. `https://dcr.example.com`): exposes `/connect/dcr`, validates bearer tokens from IdentityServer, writes clients into the **same** database.

## 1. IdentityServer changes

Switch from in-memory clients to the EF configuration store so dynamically registered clients are visible:

```csharp
builder.Services.AddIdentityServer()
    .AddConfigurationStore(o => o.ConfigureDbContext = b => b.UseSqlServer(cs))
    .AddOperationalStore(o => o.ConfigureDbContext = b => b.UseSqlServer(cs));
```

Keep `dcr.manager` (client credentials, scope `IdentityServer.Configuration`) and add an API resource so tokens have the right audience:

```csharp
new ApiResource("IdentityServer.Configuration") { Scopes = { "IdentityServer.Configuration" } }
```

Remove any `MapDynamicClientRegistration()` from the IdentityServer host.

## 2. DCR host project

```xml
<Project Sdk="Microsoft.NET.Sdk.Web">
  <PropertyGroup>
    <TargetFramework>net10.0</TargetFramework>
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Duende.IdentityServer.Configuration" Version="8.0.0" />
    <PackageReference Include="Duende.IdentityServer.Configuration.EntityFramework" Version="8.0.0" />
    <PackageReference Include="Microsoft.AspNetCore.Authentication.JwtBearer" Version="10.0.0" />
    <PackageReference Include="Microsoft.EntityFrameworkCore.SqlServer" Version="10.0.0" />
  </ItemGroup>
</Project>
```

```csharp
// DcrHost/Program.cs
var builder = WebApplication.CreateBuilder(args);
var cs = builder.Configuration.GetConnectionString("IdentityServer");

builder.Services.AddIdentityServerConfiguration(options =>
{
    options.IdentityServerBaseUrl = "https://identity.example.com";
})
.AddClientConfigurationStore(); // EF store - same DB IdentityServer reads

// ConfigurationDbContext for the client store, pointing at the shared DB
builder.Services.AddConfigurationDbContext<ConfigurationDbContext>(options =>
{
    options.ConfigureDbContext = b => b.UseSqlServer(cs);
});

builder.Services.AddAuthentication("dcr")
    .AddJwtBearer("dcr", options =>
    {
        options.Authority = "https://identity.example.com";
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

// Optional: custom validator (restrict grant types, PKCE, HTTPS redirects)
// builder.Services.AddIdentityServerConfiguration().AddDynamicClientRegistrationValidator<CustomDcrValidator>();

var app = builder.Build();

app.UseHttpsRedirection();
app.UseAuthentication();
app.UseAuthorization();

app.MapDynamicClientRegistration().RequireAuthorization("dcr");

app.Run();
```

```json
// DcrHost/appsettings.json
{
  "ConnectionStrings": { "IdentityServer": "Server=...;Database=IdentityServer;..." }
}
```

`IdentityServerBaseUrl` tells the Configuration API where IdentityServer lives (used e.g. for discovery/metadata); the JWT bearer `Authority` lets the host validate tokens issued by IdentityServer.

## 3. Flow

1. `dcr.manager` gets a token from `https://identity.example.com/connect/token` (scope `IdentityServer.Configuration`).
2. Calls `POST https://dcr.example.com/connect/dcr` with the bearer token.
3. DCR host validates and writes the client to the shared DB.
4. The new client authenticates at IdentityServer, which reads it from the same DB.

## Notes
- Both hosts must share the client data store — this is the most common mistake.
- If IdentityServer caches clients, keep cache durations short.
- License: same Standard+ license key in both hosts.
- Never expose the DCR host's endpoint without the authorization policy.
