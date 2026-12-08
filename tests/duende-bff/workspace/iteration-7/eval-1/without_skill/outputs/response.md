# Duende BFF v4 setup for a React SPA

In BFF v4, `AddBff()` can configure the cookie and OpenID Connect handlers for you, through `ConfigureOpenIdConnect` and `ConfigureCookies`. The management endpoints (`/bff/login`, `/bff/logout`, `/bff/user`, and so on) are mapped automatically.

```csharp
// Program.cs
using Duende.Bff;
using Duende.Bff.Yarp; // only if you proxy remote APIs

var builder = WebApplication.CreateBuilder(args);

var oidc = builder.Configuration.GetSection("Oidc");

builder.Services.AddBff()
    .ConfigureOpenIdConnect(options =>
    {
        options.Authority = oidc["Authority"];          // https://idp.example.com
        options.ClientId = oidc["ClientId"];            // spa-bff-client
        options.ClientSecret = oidc["ClientSecret"];    // secret
        options.ResponseType = "code";
        options.ResponseMode = "query";
        options.UsePkce = true;

        options.GetClaimsFromUserInfoEndpoint = true;
        options.SaveTokens = true;
        options.MapInboundClaims = false;

        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("offline_access");

        options.TokenValidationParameters.NameClaimType = "name";
        options.TokenValidationParameters.RoleClaimType = "role";
    })
    .ConfigureCookies(options =>
    {
        options.Cookie.Name = "__Host-bff";
        options.Cookie.SameSite = SameSiteMode.Strict;
        options.Cookie.SecurePolicy = CookieSecurePolicy.Always;
    });

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseDefaultFiles();
app.UseStaticFiles();      // the React build output in wwwroot

app.UseRouting();
app.UseAuthentication();
app.UseBff();              // anti-forgery checks and BFF middleware
app.UseAuthorization();

// BFF management endpoints (/bff/login, /bff/logout, /bff/user, /bff/backchannel, ...)
// are mapped automatically in v4.

// Example local API used by the SPA
app.MapGet("/api/hello", () => new { message = "Hello from BFF" })
   .RequireAuthorization()
   .AsBffApiEndpoint();

app.MapFallbackToFile("index.html");

app.Run();
```

## Notes
- **Middleware order:** `UseRouting` → `UseAuthentication` → `UseBff` → `UseAuthorization`.
- **SPA calls** must send the `X-CSRF: 1` header, and `credentials: "include"` when needed. Log in by sending the browser to `/bff/login`. Get the user's claims from `/bff/user`.
- **Refresh tokens:** `offline_access` gives you a refresh token. BFF (through Duende.AccessTokenManagement) refreshes access tokens automatically.
- **Secrets:** keep the client secret in user-secrets or a vault in production, not in `appsettings.json`.
- **Server-side sessions** are recommended for production: `.AddServerSideSessions()`.
