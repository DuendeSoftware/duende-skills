```csharp
var builder = DistributedApplication.CreateBuilder(args);

var sql = builder.AddSqlServer("sql");
var identityDb = sql.AddDatabase("identityserverdb");

var identityServer = builder.AddProject<Projects.IdentityServer>("identityserver")
    .WithReference(identityDb)
    .WaitFor(identityDb);

var authority = identityServer.GetEndpoint("https");

var weatherApi = builder.AddProject<Projects.WeatherApi>("weatherapi")
    .WithEnvironment("Authentication__Authority", authority)
    .WaitFor(identityServer);

builder.AddProject<Projects.WebApp>("webapp")
    .WithReference(weatherApi)
    .WithEnvironment("Authentication__Authority", authority)
    .WithEnvironment("Authentication__ClientId", "webapp")
    .WithEnvironment("Authentication__Scopes__0", "openid")
    .WithEnvironment("Authentication__Scopes__1", "profile")
    .WithEnvironment("Authentication__Scopes__2", "weatherapi")
    .WaitFor(identityServer)
    .WaitFor(weatherApi);

builder.Build().Run();
```

`__` maps to `:` in configuration, so the apps read `Authentication:Authority` etc. Passing the `EndpointReference` (not a string) means the real allocated URL is resolved at runtime. Scopes are passed as array entries (`__0`, `__1`…); alternatively pass one space‑separated string (`Authentication__Scopes = "openid profile weatherapi"`) and split it.

Web app:
```csharp
var auth = builder.Configuration.GetSection("Authentication");
builder.Services.AddAuthentication(o => { o.DefaultScheme = "cookie"; o.DefaultChallengeScheme = "oidc"; })
    .AddCookie("cookie")
    .AddOpenIdConnect("oidc", o =>
    {
        o.Authority = auth["Authority"];
        o.ClientId = auth["ClientId"];
        o.ClientSecret = auth["ClientSecret"]; // keep secrets in user-secrets / parameters
        o.ResponseType = "code";
        o.Scope.Clear();
        foreach (var s in auth.GetSection("Scopes").Get<string[]>() ?? []) o.Scope.Add(s);
        o.SaveTokens = true;
    });
```

API:
```csharp
builder.Services.AddAuthentication().AddJwtBearer(o =>
{
    o.Authority = builder.Configuration["Authentication:Authority"];
    o.TokenValidationParameters.ValidateAudience = false; // or set Audience
});
```
For a client secret, use `builder.AddParameter("webapp-secret", secret: true)` and `WithEnvironment("Authentication__ClientSecret", param)`.
