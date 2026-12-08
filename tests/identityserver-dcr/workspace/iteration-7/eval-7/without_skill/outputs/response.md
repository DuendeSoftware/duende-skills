# Hosting DCR in a separate application

`Duende.IdentityServer.Configuration` can run in its own ASP.NET Core host. Requirements:
1. Both apps share the **same client database** (EF configuration store), so clients registered by the DCR host are visible to IdentityServer.
2. The DCR host validates access tokens issued by IdentityServer (`https://identity.example.com`).
3. The DCR host needs IdentityServer's discovery metadata (e.g. to validate requested scopes / grant types), configured via the `IdentityServerBaseUrl` option.

## DCR host: csproj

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
    <PackageReference Include="Duende.IdentityServer.EntityFramework" Version="8.0.0" />
    <PackageReference Include="Microsoft.EntityFrameworkCore.SqlServer" Version="10.0.0" />
    <PackageReference Include="Microsoft.AspNetCore.Authentication.JwtBearer" Version="10.0.0" />
  </ItemGroup>
</Project>
```

## DCR host: Program.cs

```csharp
using Duende.IdentityServer.EntityFramework.DbContexts;
using Duende.IdentityServer.EntityFramework.Options;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);
var cs = builder.Configuration.GetConnectionString("IdentityServer");

builder.Services.AddIdentityServerConfiguration(opt =>
{
    // Where the IdentityServer lives (used for discovery / metadata)
    opt.IdentityServerBaseUrl = "https://identity.example.com";
})
.AddClientConfigurationStore();

// EF ConfigurationDbContext pointing at IdentityServer's database
builder.Services.AddConfigurationDbContext<ConfigurationDbContext>(options =>
{
    options.ConfigureDbContext = b => b.UseSqlServer(cs);
});

builder.Services.AddAuthentication("token")
    .AddJwtBearer("token", options =>
    {
        options.Authority = "https://identity.example.com";
        options.MapInboundClaims = false;
        options.TokenValidationParameters.ValidateAudience = false; // or use an ApiResource audience
        options.TokenValidationParameters.ValidTypes = new[] { "at+jwt" };
    });

builder.Services.AddAuthorization(o => o.AddPolicy("DCR", p =>
{
    p.RequireAuthenticatedUser();
    p.RequireClaim("scope", "IdentityServer.Configuration");
}));

var app = builder.Build();

app.UseHttpsRedirection();
app.UseAuthentication();
app.UseAuthorization();

app.MapDynamicClientRegistration().RequireAuthorization("DCR");

app.Run();
```

## IdentityServer host changes

Replace `AddInMemoryClients` with the EF configuration store pointing at the same database:

```csharp
builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(/* ... */)
    .AddInMemoryApiScopes(/* ... includes "IdentityServer.Configuration" */)
    .AddConfigurationStore(o => o.ConfigureDbContext = b => b.UseSqlServer(cs,
        sql => sql.MigrationsAssembly(typeof(Program).Assembly.GetName().Name)));
```

Seed `web.app` and `dcr.manager` into the DB. Migrations are owned by the IdentityServer host; the DCR host just uses the context.

Optionally advertise the DCR endpoint in discovery:

```csharp
builder.Services.AddIdentityServer(o =>
{
    o.Discovery.DynamicClientRegistrationEndpoint = "https://dcr.example.com/connect/dcr"; // or via CustomEntries["registration_endpoint"]
});
```

## Flow

1. `dcr.manager` gets a token from `https://identity.example.com/connect/token` with scope `IdentityServer.Configuration`.
2. Calls `POST https://dcr.example.com/connect/dcr` with the bearer token.
3. DCR host validates, writes the client to the shared DB.
4. IdentityServer immediately sees the new client (mind client-store cache durations).
