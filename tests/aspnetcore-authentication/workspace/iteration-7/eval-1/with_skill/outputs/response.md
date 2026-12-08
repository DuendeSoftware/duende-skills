# OIDC authentication for the web app

Cookies keep the local session, and the `oidc` handler logs users in through IdentityServer with the authorization code flow. In .NET 7+, PKCE is turned on automatically. `MapInboundClaims = false` keeps claim names like `sub`, `name` and `role` as they are, instead of renaming them to XML URIs.

## Program.cs

```csharp
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authentication.OpenIdConnect;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(options =>
{
    options.DefaultScheme = CookieAuthenticationDefaults.AuthenticationScheme; // "Cookies"
    options.DefaultChallengeScheme = OpenIdConnectDefaults.AuthenticationScheme; // "oidc"
})
.AddCookie(CookieAuthenticationDefaults.AuthenticationScheme, options =>
{
    options.Cookie.Name = "webapp";
    options.Cookie.SameSite = SameSiteMode.Lax;
    options.Cookie.SecurePolicy = CookieSecurePolicy.Always;
})
.AddOpenIdConnect(OpenIdConnectDefaults.AuthenticationScheme, options =>
{
    options.Authority = builder.Configuration["Authentication:Authority"]; // https://identity.example.com
    options.ClientId = builder.Configuration["Authentication:ClientId"];   // web.app
    options.ClientSecret = builder.Configuration["Authentication:ClientSecret"]; // secret
    options.ResponseType = "code";

    options.Scope.Clear();          // remove the default scopes so none are added twice
    options.Scope.Add("openid");
    options.Scope.Add("profile");
    options.Scope.Add("api1");

    options.MapInboundClaims = false; // keep "sub", "name", "role" as they are
    options.SaveTokens = true;        // keep the access token to call api1
    options.GetClaimsFromUserInfoEndpoint = true;

    options.TokenValidationParameters = new TokenValidationParameters
    {
        NameClaimType = "name",
        RoleClaimType = "role"
    };
});

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseAuthentication();   // must come before UseAuthorization
app.UseAuthorization();

app.MapGet("/", () => "Hello World!").RequireAuthorization();

app.Run();
```

## Notes
- **Reading the settings:** the values come from the `Authentication` section in `appsettings.json`.
- **Client secret:** in production, move it to user-secrets or a key vault.
- **Claim names:** with `MapInboundClaims = false`, `User.FindFirst("sub")` returns the subject. `User.Identity.Name` reads the `name` claim.
- **Calling api1:** get the token with `await HttpContext.GetTokenAsync("access_token")`. Better still, use Duende.AccessTokenManagement so tokens are refreshed for you; that also needs the `offline_access` scope.
- **IdentityServer client:** the client must allow the code grant and the scopes `openid`, `profile` and `api1`. Its redirect URI must be `https://<app>/signin-oidc`.
