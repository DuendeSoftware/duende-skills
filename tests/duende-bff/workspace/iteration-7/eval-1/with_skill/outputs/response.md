# Duende BFF v4 setup for a React SPA

In BFF v4, `AddBff()` sets up cookie and OIDC authentication with sensible defaults. You don't add `AddCookie`/`AddOpenIdConnect` yourself, and the management endpoints (`/bff/login`, `/bff/logout`, `/bff/user`, `/bff/backchannel-logout`) are registered for you.

## Program.cs

```csharp
using Duende.Bff;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddBff()
    .ConfigureOpenIdConnect(options =>
    {
        options.Authority = builder.Configuration["Oidc:Authority"];   // https://idp.example.com
        options.ClientId = builder.Configuration["Oidc:ClientId"];     // spa-bff-client
        options.ClientSecret = builder.Configuration["Oidc:ClientSecret"]; // secret

        options.ResponseType = "code";
        options.ResponseMode = "query";

        options.GetClaimsFromUserInfoEndpoint = true;
        options.SaveTokens = true;          // required for token management
        options.MapInboundClaims = false;

        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("offline_access"); // refresh tokens
    })
    .ConfigureCookies(options =>
    {
        // IDP is on a different site (idp.example.com) → Lax.
        // Use Strict if IDP and BFF are same-site.
        options.Cookie.SameSite = SameSiteMode.Lax;
    });

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseDefaultFiles();
app.UseStaticFiles();      // serves the React build (wwwroot)

app.UseRouting();
app.UseAuthentication();
app.UseBff();              // anti-forgery (X-CSRF) middleware: after routing, before authorization
app.UseAuthorization();

// Example local API used by the SPA
app.MapGet("/api/hello", () => Results.Ok(new { message = "Hello from BFF" }))
    .RequireAuthorization()
    .AsBffApiEndpoint();

app.MapFallbackToFile("index.html");

app.Run();
```

`appsettings.json` already contains the `Oidc` section. Keep the secret in user-secrets or a vault in real deployments.

## React side

```javascript
const bffFetch = (url, opts = {}) =>
  fetch(url, { ...opts, headers: { 'X-CSRF': '1', ...opts.headers } });

// session check
const res = await bffFetch('/bff/user');
const user = res.ok ? await res.json() : null;

// login / logout are browser navigations, not fetch calls
window.location.href = '/bff/login';
const sid = user?.find(c => c.type === 'sid')?.value;
window.location.href = `/bff/logout?sid=${sid}`;
```

## Notes
- `offline_access` together with `SaveTokens = true` lets BFF (through Duende.AccessTokenManagement) refresh tokens automatically.
- Tokens never reach the browser. The browser only gets an HTTP-only session cookie.
- For production, add server-side sessions (`AddEntityFrameworkServerSideSessions`) and a shared Data Protection key ring if you run more than one instance.
