# IdentityServer behind Nginx at https://id.mycompany.com

```csharp
using Microsoft.AspNetCore.HttpOverrides;

var builder = WebApplication.CreateBuilder(args);

// trust Nginx's X-Forwarded-* headers
builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto | ForwardedHeaders.XForwardedHost;
    options.KnownNetworks.Clear(); // or add your proxy's network/IP
    options.KnownProxies.Clear();
});

builder.Services.AddIdentityServer(options =>
    {
        // fixed issuer, independent of the incoming host/scheme
        options.IssuerUri = "https://id.mycompany.com";

        // authentication cookie: 8 hours, absolute
        options.Authentication.CookieLifetime = TimeSpan.FromHours(8);
        options.Authentication.CookieSlidingExpiration = false;

        // PAR required for all clients
        options.PushedAuthorization.Required = true;
        options.PushedAuthorization.Lifetime = 600; // seconds a request_uri is valid
    })
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    // in-memory stores don't need caching; these apply to stores like EF
    .AddConfigurationStoreCache();

builder.Services.Configure<Duende.IdentityServer.Configuration.IdentityServerOptions>(options =>
{
    options.Caching.ClientStoreExpiration = TimeSpan.FromMinutes(10);
    options.Caching.ResourceStoreExpiration = TimeSpan.FromMinutes(10);
    options.Caching.CorsExpiration = TimeSpan.FromMinutes(10);
});

var app = builder.Build();

app.UseForwardedHeaders(); // must come before UseIdentityServer
app.UseIdentityServer();

app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

(You can also set the caching options directly in the `AddIdentityServer(options => ...)` lambda: `options.Caching.ClientStoreExpiration = ...`.)

With the EF configuration store, enable the caching decorators:
```csharp
.AddConfigurationStore(o => { /* db */ })
.AddConfigurationStoreCache();
// or individually: .AddClientStoreCache<ClientStore>().AddResourceStoreCache<ResourceStore>()
```

## Notes
- **IssuerUri:** setting it explicitly keeps `iss` stable. However, it's usually better to configure forwarded headers correctly and leave IssuerUri unset, so that discovery endpoint URLs are also correct. Do both: forwarded headers make the endpoint URLs use `https://id.mycompany.com`, and IssuerUri pins `iss`.
- **Nginx** must send `X-Forwarded-Proto` and `X-Forwarded-Host`:
  ```nginx
  proxy_set_header Host $host;
  proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
  proxy_set_header X-Forwarded-Proto $scheme;
  proxy_set_header X-Forwarded-Host $host;
  ```
- **PAR required:** every client must first POST to `/connect/par`. Front-channel authorize requests without `request_uri` are rejected. You can also set `RequirePushedAuthorization` per client.
- **Cache:** changes to clients and resources in the database take up to 10 minutes to apply.
