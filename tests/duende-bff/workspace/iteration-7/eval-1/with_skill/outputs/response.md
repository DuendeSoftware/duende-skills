# Duende BFF v4 setup for a React SPA

`Program.cs`:

```csharp
using Duende.Bff;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddBff()
    .ConfigureOpenIdConnect(options =>
    {
        options.Authority = builder.Configuration["Oidc:Authority"]; // https://idp.example.com
        options.ClientId = builder.Configuration["Oidc:ClientId"];   // spa-bff-client
        options.ClientSecret = builder.Configuration["Oidc:ClientSecret"]; // secret
        options.ResponseType = "code";
        options.ResponseMode = "query";

        options.GetClaimsFromUserInfoEndpoint = true;
        options.SaveTokens = true;          // required so BFF/ATM can use and refresh tokens
        options.MapInboundClaims = false;

        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("offline_access"); // refresh tokens
    })
    .ConfigureCookies(options =>
    {
        // IdP is on a different site (idp.example.com) -> Lax. Use Strict if same-site.
        options.Cookie.SameSite = SameSiteMode.Lax;
    });

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseDefaultFiles();
app.UseStaticFiles();      // serves the React build (wwwroot)

app.UseRouting();
app.UseAuthentication();
app.UseBff();              // anti-forgery (X-CSRF) enforcement; after UseRouting, before UseAuthorization
app.UseAuthorization();

// Example local API for the SPA
app.MapGet("/api/hello", () => Results.Ok(new { message = "Hello" }))
    .RequireAuthorization()
    .AsBffApiEndpoint();

app.MapFallbackToFile("index.html");

app.Run();
```

Notes:
- In v4 you do **not** call `AddAuthentication().AddCookie().AddOpenIdConnect()` yourself, and you do **not** call `MapBffManagementEndpoints()`: `/bff/login`, `/bff/logout`, `/bff/user`, `/bff/backchannel-logout` are registered automatically.
- In production, add server-side sessions (`AddEntityFrameworkServerSideSessions`) and shared Data Protection keys.
- In React: log in with `window.location.href = '/bff/login'`, check session with `fetch('/bff/user', { headers: { 'X-CSRF': '1' } })`, and send `X-CSRF: 1` on every API call. Log out via `/bff/logout?sid=...` (sid from `/bff/user`).
