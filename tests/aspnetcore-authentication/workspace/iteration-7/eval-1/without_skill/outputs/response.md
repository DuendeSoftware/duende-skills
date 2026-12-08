# OIDC authentication for the web app

```csharp
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authentication.OpenIdConnect;
using Microsoft.IdentityModel.Protocols.OpenIdConnect;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(options =>
{
    options.DefaultScheme = CookieAuthenticationDefaults.AuthenticationScheme;
    options.DefaultChallengeScheme = OpenIdConnectDefaults.AuthenticationScheme;
})
.AddCookie(CookieAuthenticationDefaults.AuthenticationScheme)
.AddOpenIdConnect(OpenIdConnectDefaults.AuthenticationScheme, options =>
{
    var auth = builder.Configuration.GetSection("Authentication");
    options.Authority = auth["Authority"];        // https://identity.example.com
    options.ClientId = auth["ClientId"];          // web.app
    options.ClientSecret = auth["ClientSecret"];  // secret (use user-secrets / key vault in prod)

    options.ResponseType = OpenIdConnectResponseType.Code; // auth code + PKCE (UsePkce is true by default)
    options.UsePkce = true;

    options.Scope.Clear();
    options.Scope.Add("openid");
    options.Scope.Add("profile");
    options.Scope.Add("api1");

    options.SaveTokens = true;                    // keep access token for calling api1
    options.GetClaimsFromUserInfoEndpoint = true;

    // Keep JWT claim names ("sub", "name", "role") instead of XML URI claim types
    options.MapInboundClaims = false;
    options.TokenValidationParameters.NameClaimType = "name";
    options.TokenValidationParameters.RoleClaimType = "role";
});

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseHttpsRedirection();
app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", () => "Hello World!").RequireAuthorization();

app.Run();
```

Notes:
- `MapInboundClaims = false` disables the `JwtSecurityTokenHandler`/`JsonWebTokenHandler` mapping of `sub` → `http://schemas.xmlsoap.org/.../nameidentifier`, etc. Alternatively call `JwtSecurityTokenHandler.DefaultInboundClaimTypeMap.Clear()` globally.
- Setting `NameClaimType`/`RoleClaimType` keeps `User.Identity.Name` and `IsInRole` working with the unmapped names.
- Don't keep the secret in appsettings.json for production; use user secrets or a vault.
- The client `web.app` must be registered at IdentityServer with the `authorization_code` grant, redirect URI `https://<app>/signin-oidc`, post-logout redirect `https://<app>/signout-callback-oidc`, and allowed scopes openid, profile, api1.
