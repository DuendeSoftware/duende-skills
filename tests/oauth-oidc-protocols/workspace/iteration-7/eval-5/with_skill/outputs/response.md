# Don't read user info from the access token

The root cause is a protocol misuse. **Access tokens are opaque to the client.** They're meant for the **API** (the resource server), which is their audience. Their format can be JWT or reference, and it can change at any time, exactly as you've seen. Clients should never parse them, and should never use them to work out *who the user is*.

To get user identity in the client, use OpenID Connect:
1. **The ID token.** It's always a JWT, its audience is *your client*, and it's validated by your OIDC handler. It carries `sub` and the identity claims you asked for.
2. **The UserInfo endpoint.** Call it with the access token to fetch profile claims such as `name` and `email`. IdentityServer validates the token (JWT or reference), so this works whatever the format.

## ❌ What you have now
```csharp
var jwt = new JwtSecurityTokenHandler().ReadJwtToken(accessToken); // breaks with reference tokens
var name = jwt.Claims.First(c => c.Type == "name").Value;
```

## ✅ ASP.NET Core web app: let the OIDC handler build the user
Request the `profile` and `email` scopes and enable UserInfo. The claims then end up in `User`, which comes from the ID token plus UserInfo.

```csharp
using Microsoft.AspNetCore.Authentication;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(o =>
{
    o.DefaultScheme = "cookie";
    o.DefaultChallengeScheme = "oidc";
})
.AddCookie("cookie")
.AddOpenIdConnect("oidc", o =>
{
    o.Authority = builder.Configuration["IdentityServer:Authority"];
    o.ClientId = "web.app";
    o.ClientSecret = builder.Configuration["Oidc:ClientSecret"];
    o.ResponseType = "code";
    o.Scope.Clear();
    o.Scope.Add("openid");
    o.Scope.Add("profile");   // name, given_name, ...
    o.Scope.Add("email");     // email, email_verified
    o.Scope.Add("api1");
    o.GetClaimsFromUserInfoEndpoint = true;   // fetch identity claims from /connect/userinfo
    o.MapInboundClaims = false;               // keep "name"/"email" as-is
    o.TokenValidationParameters.NameClaimType = "name";
    o.ClaimActions.MapUniqueJsonKey("email", "email");
    o.SaveTokens = true;                       // keep access token only to forward to the API
});

builder.Services.AddAuthorization();

var app = builder.Build();
app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", (HttpContext ctx) => new
{
    Sub = ctx.User.FindFirst("sub")?.Value,
    Name = ctx.User.Identity?.Name,
    Email = ctx.User.FindFirst("email")?.Value
}).RequireAuthorization();

app.MapGet("/data", async (HttpContext ctx, IHttpClientFactory f) =>
{
    var token = await ctx.GetTokenAsync("access_token");
    var api = f.CreateClient();
    api.SetBearerToken(token!);     // just forward it, don't inspect it
    return await api.GetStringAsync("https://api.example.com/data");
}).RequireAuthorization();

app.Run();
```

## ✅ Calling UserInfo explicitly (any client type) with IdentityModel
```csharp
using IdentityModel.Client;

var http = new HttpClient();
var disco = await http.GetDiscoveryDocumentAsync("https://identity.example.com");
if (disco.IsError) throw new Exception(disco.Error);

var userInfo = await http.GetUserInfoAsync(new UserInfoRequest
{
    Address = disco.UserInfoEndpoint,
    Token = accessToken            // works for JWT and reference tokens alike
});
if (userInfo.IsError) throw new Exception(userInfo.Error);

var name  = userInfo.Claims.FirstOrDefault(c => c.Type == "name")?.Value;
var email = userInfo.Claims.FirstOrDefault(c => c.Type == "email")?.Value;
```

The access token used here must include the `openid` scope (plus `profile` and `email`) for UserInfo to return those claims.

## Server-side checks (IdentityServer)
- The client's `AllowedScopes` includes `openid`, `profile`, `email`, and the `IdentityResources` for them are registered (`new IdentityResources.OpenId()`, `.Profile()`, `.Email()`).
- Your `IProfileService` emits `name` and `email` when they're requested. Identity claims go to the ID token and UserInfo, not to the access token.
- If you need the claims in the ID token directly, set `AlwaysIncludeUserClaimsInIdToken = true`. Prefer UserInfo, which keeps the ID token small.

## Rule of thumb
| Need | Use |
|---|---|
| Who is the user (in the client)? | ID token / `User` claims / UserInfo |
| Call an API | Access token, forwarded as-is |
| Validate the access token | Only the API (JWT validation or introspection) |

If you follow this, switching between JWT and reference tokens won't affect the client at all.
