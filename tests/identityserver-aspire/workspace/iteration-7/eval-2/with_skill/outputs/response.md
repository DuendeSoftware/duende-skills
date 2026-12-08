# Passing OIDC settings from the AppHost

```csharp
var builder = DistributedApplication.CreateBuilder(args);

var sqlServer = builder.AddSqlServer("sql");
var identityDb = sqlServer.AddDatabase("identitydb");

var identityServer = builder.AddProject<Projects.IdentityServer>("identity-server")
    .WithReference(identityDb)
    .WaitFor(sqlServer);

// API: only needs the authority (JWT Bearer)
var api = builder.AddProject<Projects.WeatherApi>("weather-api")
    .WithReference(identityServer)
    .WaitFor(identityServer)
    .WithEnvironment("Authentication__Authority", identityServer.GetEndpoint("https"));

// Web app: authority, client id and scopes (OIDC)
var webApp = builder.AddProject<Projects.WebApp>("web-app")
    .WithReference(identityServer)
    .WaitFor(identityServer)
    .WithReference(api)
    .WithEnvironment("Authentication__Authority", identityServer.GetEndpoint("https"))
    .WithEnvironment("Authentication__ClientId", "web-app")
    .WithEnvironment("Authentication__Scopes__0", "openid")
    .WithEnvironment("Authentication__Scopes__1", "profile")
    .WithEnvironment("Authentication__Scopes__2", "weather.read");

builder.Build().Run();
```

`__` maps to `:` in configuration, so the apps see `Authentication:Authority`, `Authentication:ClientId`, `Authentication:Scopes:0..2` — plain `IConfiguration`, no Aspire service-discovery dependency in app code. Keep the client secret out of plain literals (use `builder.AddParameter("webapp-secret", secret: true)` and `WithEnvironment("Authentication__ClientSecret", secretParam)`).

## Web app (`Program.cs`)

```csharp
builder.Services.AddAuthentication(o =>
{
    o.DefaultScheme = CookieAuthenticationDefaults.AuthenticationScheme;
    o.DefaultChallengeScheme = OpenIdConnectDefaults.AuthenticationScheme;
})
.AddCookie()
.AddOpenIdConnect(o =>
{
    o.Authority = builder.Configuration["Authentication:Authority"];
    o.ClientId = builder.Configuration["Authentication:ClientId"];
    o.ClientSecret = builder.Configuration["Authentication:ClientSecret"];
    o.ResponseType = "code";
    o.SaveTokens = true;
    o.Scope.Clear();
    foreach (var scope in builder.Configuration.GetSection("Authentication:Scopes").Get<string[]>() ?? [])
        o.Scope.Add(scope);
});
```

## API (`Program.cs`)

```csharp
builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(o =>
    {
        o.Authority = builder.Configuration["Authentication:Authority"];
        o.TokenValidationParameters.ValidateAudience = false; // or set o.Audience
    });
```

Notes:
- `WaitFor(identityServer)` is needed so discovery/JWKS are reachable at startup; IdentityServer must expose `/health`.
- Don't set `IdentityServer__IssuerUri` unless the internal URL differs from what clients see — a mismatched `iss` breaks token validation.
