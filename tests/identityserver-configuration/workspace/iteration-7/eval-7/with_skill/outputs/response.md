# IdentityServer behind Nginx at https://id.mycompany.com

## Program.cs

```csharp
using Microsoft.AspNetCore.HttpOverrides;

var builder = WebApplication.CreateBuilder(args);

// Honour X-Forwarded-For / X-Forwarded-Proto / X-Forwarded-Host from Nginx
builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor
                             | ForwardedHeaders.XForwardedProto
                             | ForwardedHeaders.XForwardedHost;
    // Trust only your proxy
    options.KnownProxies.Add(System.Net.IPAddress.Parse("10.0.0.10"));
});

builder.Services.AddIdentityServer(options =>
{
    // Fixed public issuer so tokens/discovery don't contain the internal host
    options.IssuerUri = "https://id.mycompany.com";

    // Auth cookie: 8 hours, absolute
    options.Authentication.CookieLifetime = TimeSpan.FromHours(8);
    options.Authentication.CookieSlidingExpiration = false;

    // Require Pushed Authorization Requests for every client
    options.PushedAuthorization.Required = true;

    // Store caching expiration
    options.Caching.ClientStoreExpiration = TimeSpan.FromMinutes(10);
    options.Caching.ResourceStoreExpiration = TimeSpan.FromMinutes(10);

    options.Events.RaiseErrorEvents = true;
    options.Events.RaiseInformationEvents = true;
    options.Events.RaiseFailureEvents = true;
    options.Events.RaiseSuccessEvents = true;
})
    // Caching only applies when the caching store decorators are registered
    .AddInMemoryCaching()
    .AddConfigurationStoreCache()
    // e.g. .AddEntityFrameworkConfigurationStore(...) or AddClientStoreCache<T>() / AddResourceStoreCache<T>()
    ;

var app = builder.Build();

app.UseForwardedHeaders(); // must run before IdentityServer
app.UseIdentityServer();
app.UseAuthorization();

app.MapGet("/", () => "IdentityServer is running");

app.Run();
```

## Notes

- **IssuerUri:** setting it guarantees `iss` = `https://id.mycompany.com`. Forwarded headers are still needed so other discovery URLs (endpoints, `jwks_uri`) and redirects use the public scheme/host instead of `http://localhost:5000`. Alternatively, rely on forwarded headers alone and leave `IssuerUri` unset (preferred if you might ever need multiple issuers or Spaces — with Spaces a fixed `IssuerUri` makes startup fail).
- Nginx must send the headers:
  ```nginx
  proxy_set_header Host $host;
  proxy_set_header X-Forwarded-Proto $scheme;
  proxy_set_header X-Forwarded-Host $host;
  proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
  ```
- **Cookie:** `CookieSlidingExpiration = false` → users must re-authenticate exactly 8 hours after sign-in.
- **PAR:** `PushedAuthorization.Required = true` forces every client to POST to `/connect/par` first; front-channel requests without a `request_uri` are rejected. Clients need PAR support (ASP.NET Core 9+ OIDC handler uses PAR automatically when advertised; set `PushedAuthorizationBehavior = Require`). Requires a license edition that includes PAR.
- **Caching:** the `Caching.*Expiration` values only take effect when the caching stores are registered (`AddConfigurationStoreCache()` for EF, or `AddClientStoreCache<T>`/`AddResourceStoreCache<T>` for custom stores). Changes to clients/resources take up to 10 minutes to be picked up.
